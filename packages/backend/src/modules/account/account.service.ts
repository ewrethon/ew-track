import { BadRequestException, ConflictException, Injectable, Logger } from '@nestjs/common';
import { SupabaseService } from '../../shared/services/supabase.service';
import { StripeService } from '../stripe/stripe.service';
import { isValidTaxId, normalizeDigits, TaxIdType } from '../../shared/helpers/tax-id';

@Injectable()
export class AccountService {
  private readonly logger = new Logger(AccountService.name);

  constructor(
    private readonly supabase: SupabaseService,
    private readonly stripe: StripeService,
  ) {}

  async updateProfile(
    userId: string,
    userEmail: string,
    dto: { name: string },
  ): Promise<{ name: string }> {
    const client = this.supabase.getClient();
    const newName = dto.name.trim();

    const { data: prev, error: readErr } = await client
      .from('profiles')
      .select('name')
      .eq('user_id', userId)
      .maybeSingle();

    if (readErr) {
      throw new Error(`Failed to read profile: ${readErr.message}`);
    }

    const prevName = prev?.name ?? '';

    if (prevName === newName) {
      return { name: newName };
    }

    const { error: updateErr } = await client
      .from('profiles')
      .update({ name: newName, updated_at: new Date().toISOString() })
      .eq('user_id', userId);

    if (updateErr) {
      throw new Error(`Failed to update profile: ${updateErr.message}`);
    }

    return { name: newName };
  }

  async updateTaxId(
    userId: string,
    userEmail: string,
    dto: { type: TaxIdType; value: string },
  ): Promise<{ type: TaxIdType; value: string; stripeSynced: boolean }> {
    const digits = normalizeDigits(dto.value);

    if (!isValidTaxId(dto.type, digits)) {
      const msg = dto.type === 'cpf' ? 'CPF inválido' : 'CNPJ inválido';
      throw new BadRequestException(msg);
    }

    const client = this.supabase.getClient();

    // Read previous values
    const { data: prev, error: readErr } = await client
      .from('profiles')
      .select('cpf, cnpj')
      .eq('user_id', userId)
      .maybeSingle();
    if (readErr) {
      throw new Error(`Failed to read profile: ${readErr.message}`);
    }

    const newPair = dto.type === 'cpf'
      ? { cpf: digits, cnpj: null }
      : { cpf: null, cnpj: digits };

    // Idempotent no-op
    if (
      (dto.type === 'cpf' && prev?.cpf === digits) ||
      (dto.type === 'cnpj' && prev?.cnpj === digits)
    ) {
      return { type: dto.type, value: digits, stripeSynced: true };
    }

    // Update profile
    const { error: updErr } = await client
      .from('profiles')
      .update({ ...newPair, updated_at: new Date().toISOString() })
      .eq('user_id', userId);
    if (updErr) {
      const isConflict = (updErr as any).code === '23505';
      const errMsg = isConflict
        ? (dto.type === 'cpf' ? 'Este CPF já está cadastrado' : 'Este CNPJ já está cadastrado')
        : updErr.message;
      if (isConflict) throw new ConflictException(errMsg);
      throw new Error(`Failed to update tax_id: ${updErr.message}`);
    }

    // Sync Stripe (best-effort)
    const { data: sub } = await client
      .from('subscriptions')
      .select('stripe_customer_id')
      .eq('user_id', userId)
      .maybeSingle();

    const customerId = sub?.stripe_customer_id ?? null;
    let stripeSynced = false;

    if (customerId) {
      try {
        const stripe = this.stripe.getClient();

        // Create-first then delete-old: if anything after create fails, the
        // customer still has a valid tax_id (the new one), instead of being
        // left with no tax_id at all.
        const created = await stripe.customers.createTaxId(customerId, {
          type: dto.type === 'cpf' ? 'br_cpf' : 'br_cnpj',
          value: digits,
        });

        const existing = await stripe.customers.listTaxIds(customerId);
        for (const t of existing.data ?? []) {
          if ((t.type === 'br_cpf' || t.type === 'br_cnpj') && t.id !== created.id) {
            await stripe.customers.deleteTaxId(customerId, t.id);
          }
        }

        await stripe.customers.update(customerId, {
          metadata: {
            cpf: newPair.cpf ?? '',
            cnpj: newPair.cnpj ?? '',
          },
        });
        stripeSynced = true;
      } catch (err: any) {
        this.logger.warn(`Stripe tax_id sync failed for user ${userId}: ${err?.message}`);
        stripeSynced = false;
      }
    }

    return { type: dto.type, value: digits, stripeSynced };
  }

  async updateEmail(
    userId: string,
    userEmail: string,
    dto: { email: string },
  ): Promise<{ email: string; stripeSynced: boolean }> {
    const newEmail = dto.email.trim().toLowerCase();

    // Idempotent no-op: same email
    if (userEmail.toLowerCase() === newEmail) {
      return { email: newEmail, stripeSynced: false };
    }

    const client = this.supabase.getClient();

    // 1) Duplicidade (validation stage)
    try {
      const { data: list, error: listErr } = await client.auth.admin.listUsers({ email: newEmail } as any);
      if (listErr) throw new Error(listErr.message);
      const taken = list?.users?.find((u: any) => u.email?.toLowerCase() === newEmail && u.id !== userId);
      if (taken) {
        const msg = 'Este e-mail já está em uso';
        throw new ConflictException(msg);
      }
    } catch (err: any) {
      if (err instanceof ConflictException) throw err;
      // listUsers itself failed — log and continue (Auth update is the real gate).
      this.logger.warn(`listUsers failed during email duplicity check: ${err?.message}`);
    }

    // 2) Auth update (mandatory)
    const { error: authErr } = await client.auth.admin.updateUserById(userId, {
      email: newEmail,
      email_confirm: true,
    } as any);
    if (authErr) {
      throw new Error(`Failed to update auth email: ${authErr.message}`);
    }

    // 3) DB update (the trigger from migration 20260502170000 also covers this,
    //    but we update explicitly to keep response and downstream consistent).
    const { error: dbErr } = await client
      .from('profiles')
      .update({ email: newEmail, updated_at: new Date().toISOString() })
      .eq('user_id', userId);
    if (dbErr) {
      throw new Error(`Failed to update profile email: ${dbErr.message}`);
    }

    // 4) Stripe (best-effort)
    const { data: sub } = await client
      .from('subscriptions')
      .select('stripe_customer_id')
      .eq('user_id', userId)
      .maybeSingle();
    const customerId = sub?.stripe_customer_id ?? null;
    let stripeSynced = false;
    if (customerId) {
      try {
        await this.stripe.getClient().customers.update(customerId, { email: newEmail });
        stripeSynced = true;
      } catch (err: any) {
        this.logger.warn(`Stripe email sync failed for user ${userId}: ${err?.message}`);
        stripeSynced = false;
      }
    }

    // 5) Revoke sessions (best-effort but loud)
    try {
      await (client.auth.admin as any).signOut(userId, 'global');
    } catch (err: any) {
      this.logger.warn(`signOut(global) failed for user ${userId}: ${err?.message}`);
    }

    return { email: newEmail, stripeSynced };
  }

  async updatePassword(
    userId: string,
    userEmail: string,
    dto: { password: string },
  ): Promise<{ ok: true }> {
    const client = this.supabase.getClient();
    const { error } = await client.auth.admin.updateUserById(userId, {
      password: dto.password,
    });

    if (error) {
      throw new Error(`Failed to update password: ${error.message}`);
    }

    return { ok: true };
  }
}
