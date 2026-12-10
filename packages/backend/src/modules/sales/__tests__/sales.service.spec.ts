import { Test, TestingModule } from '@nestjs/testing';
import { SalesService } from '../sales.service';
import { SupabaseService } from '../../../shared/services/supabase.service';
import { PlanLimitsService } from '../../plan-limits/plan-limits.service';
import { VisitorMatchingService } from '../../tracking/visitor-matching.service';

const mockSupabase = {
  getClient: jest.fn().mockReturnValue({
    from: jest.fn().mockReturnThis(),
    select: jest.fn().mockReturnThis(),
    eq: jest.fn().mockReturnThis(),
    in: jest.fn().mockReturnThis(),
    gte: jest.fn().mockReturnThis(),
    lt: jest.fn().mockReturnThis(),
    order: jest.fn().mockReturnThis(),
    insert: jest.fn().mockResolvedValue({ data: [{ id: 'sale-default' }], error: null }),
    maybeSingle: jest.fn().mockResolvedValue({ data: null, error: null }),
  }),
};

const mockPlanLimits = {
  checkSaleAcceptance: jest.fn(),
  invalidate: jest.fn().mockResolvedValue(undefined),
};

const mockVisitorMatching = {
  matchSale: jest.fn().mockResolvedValue(undefined),
};

describe('SalesService', () => {
  let service: SalesService;

  beforeEach(async () => {
    jest.clearAllMocks();

    const module: TestingModule = await Test.createTestingModule({
      providers: [
        SalesService,
        { provide: SupabaseService, useValue: mockSupabase },
        { provide: PlanLimitsService, useValue: mockPlanLimits },
        { provide: VisitorMatchingService, useValue: mockVisitorMatching },
      ],
    }).compile();

    service = module.get<SalesService>(SalesService);
  });

  describe('upsertFromWebhook (plan limit)', () => {


    it('skips limit check when status != approved', async () => {
      const checkMock = jest.fn();
      (service as any).planLimits = { checkSaleAcceptance: checkMock, invalidate: jest.fn() };
      jest.spyOn(service as any, 'persist').mockResolvedValue({ id: 'sale-2' });

      await service.upsertFromWebhook({
        user_id: 'user-1', status: 'pending',
        external_id: 'ext-1', platform: 'kiwify',
      } as any);

      expect(checkMock).not.toHaveBeenCalled();
    });

    it('skips decision if external_id already exists (idempotent)', async () => {
      const checkMock = jest.fn();
      (service as any).planLimits = { checkSaleAcceptance: checkMock, invalidate: jest.fn() };
      jest.spyOn(service as any, 'findByExternalId')
        .mockResolvedValue({ id: 'existing' });

      const result = await service.upsertFromWebhook({
        user_id: 'user-1', status: 'approved',
        external_id: 'ext-1', platform: 'kiwify',
      } as any);

      expect(result).toEqual({ id: 'existing' });
      expect(checkMock).not.toHaveBeenCalled();
    });

  });

  describe('upsertFromWebhook (rastreio de visitantes)', () => {
    beforeEach(() => {
      (service as any).planLimits = {
        checkSaleAcceptance: jest.fn().mockResolvedValue({ allowed: true, overage: false }),
        invalidate: jest.fn().mockResolvedValue(undefined),
      };
      jest.spyOn(service as any, 'findByExternalId').mockResolvedValue(null);
    });

    it('tenta casar a venda aprovada com uma visita depois de gravar', async () => {
      jest.spyOn(service as any, 'persist').mockResolvedValue({ id: 'sale-9' });

      await service.upsertFromWebhook({ user_id: 'user-1', status: 'approved', external_id: 'ext-9' });

      expect(mockVisitorMatching.matchSale).toHaveBeenCalledWith('sale-9');
    });

    it('tenta casar tambem a venda pendente', async () => {
      jest.spyOn(service as any, 'persist').mockResolvedValue({ id: 'sale-p' });

      await service.upsertFromWebhook({ user_id: 'user-1', status: 'pending', external_id: 'ext-p' });

      expect(mockVisitorMatching.matchSale).toHaveBeenCalledWith('sale-p');
    });

    it('nao casa de novo uma venda repetida (webhook reenviado)', async () => {
      jest.spyOn(service as any, 'findByExternalId').mockResolvedValue({ id: 'existing' });

      await service.upsertFromWebhook({ user_id: 'user-1', status: 'approved', external_id: 'ext-1' });

      expect(mockVisitorMatching.matchSale).not.toHaveBeenCalled();
    });

    it('tira o marcador stl_ do ad_id, mas guarda no metadata para o casamento', async () => {
      const persistSpy = jest.spyOn(service as any, 'persist').mockResolvedValue({ id: 'sale-s' });

      await service.upsertFromWebhook({
        user_id: 'user-1', status: 'approved', external_id: 'ext-s',
        ad_id: 'stl_0b7c9f4e-1a2b-4c3d-8e9f-001122334455',
        metadata: { original_amount: 97 },
      });

      expect(persistSpy).toHaveBeenCalledWith(expect.objectContaining({
        ad_id: null,
        metadata: {
          original_amount: 97,
          tracking_ref: 'stl_0b7c9f4e-1a2b-4c3d-8e9f-001122334455',
        },
      }));
    });

    it('mantem o ad_id numerico', async () => {
      const persistSpy = jest.spyOn(service as any, 'persist').mockResolvedValue({ id: 'sale-n' });

      await service.upsertFromWebhook({
        user_id: 'user-1', status: 'approved', external_id: 'ext-n', ad_id: '120245519580910309',
      });

      expect(persistSpy).toHaveBeenCalledWith(expect.objectContaining({ ad_id: '120245519580910309' }));
    });
  });

  describe('upsertManyImported', () => {
    it('batch-upserts with source=import and blocked_by_limit=false, returns inserted ids', async () => {
      (service as any).supabase = {
        getClient: () => ({
          from: () => ({
            upsert: (rows: any[], _opts: any) => ({
              select: () => Promise.resolve({
                data: rows.map((r, i) => ({ id: `id-${i}`, external_id: r.external_id })),
                error: null,
              }),
            }),
          }),
        }),
      };

      const rows = [
        { external_id: 'HP1', workspace_id: 'ws-1', user_id: 'u-1', amount: 10, currency: 'BRL', status: 'approved', sold_at: '2026-04-20T20:00:00Z' },
        { external_id: 'HP2', workspace_id: 'ws-1', user_id: 'u-1', amount: 20, currency: 'BRL', status: 'approved', sold_at: '2026-04-20T20:05:00Z' },
      ];

      const result = await service.upsertManyImported(rows as any);

      expect(result).toHaveLength(2);
      expect(result[0].external_id).toBe('HP1');
      expect(result[1].external_id).toBe('HP2');
    });

    it('chunks rows into batches of 500', async () => {
      const calls: number[] = [];
      (service as any).supabase = {
        getClient: () => ({
          from: () => ({
            upsert: (rows: any[]) => {
              calls.push(rows.length);
              return {
                select: () => Promise.resolve({
                  data: rows.map((r, i) => ({ id: `id-${i}`, external_id: r.external_id })),
                  error: null,
                }),
              };
            },
          }),
        }),
      };

      const rows = Array.from({ length: 1001 }, (_, i) => ({
        external_id: `HP${i}`,
        workspace_id: 'ws-1',
        user_id: 'u-1',
        amount: 10,
        currency: 'BRL',
        status: 'approved',
        sold_at: '2026-04-20T20:00:00Z',
      }));

      await service.upsertManyImported(rows as any);

      expect(calls).toEqual([500, 500, 1]);
    });

    it('stamps source=import and blocked_by_limit=false on every row regardless of caller input', async () => {
      let receivedRows: any[] = [];
      (service as any).supabase = {
        getClient: () => ({
          from: () => ({
            upsert: (rows: any[]) => {
              receivedRows = rows;
              return {
                select: () => Promise.resolve({
                  data: rows.map((r, i) => ({ id: `id-${i}`, external_id: r.external_id })),
                  error: null,
                }),
              };
            },
          }),
        }),
      };

      await service.upsertManyImported([
        { external_id: 'HP1', workspace_id: 'ws-1', user_id: 'u-1', amount: 10, currency: 'BRL', status: 'approved', sold_at: '2026-04-20T20:00:00Z', source: 'webhook', blocked_by_limit: true },
      ] as any);

      expect(receivedRows[0].source).toBe('import');
      expect(receivedRows[0].blocked_by_limit).toBe(false);
    });
  });
});
