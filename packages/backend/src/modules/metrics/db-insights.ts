/**
 * Métricas de anúncio lidas do banco (daily_ad_spend), no mesmo formato que
 * as buscas da Graph API devolvem em LiveMetricsService.
 *
 * Usado quando a área não tem conexão ativa com o Facebook mas tem gasto
 * gravado: a área de demonstração (supabase/dados_demo.sql) e uma conta cuja
 * conexão caiu depois de sincronizar. Assim Campanhas, Dashboard e o funil
 * mostram o que já está no banco em vez de ficar vazios.
 */

/** ad_account_id da conexão "do banco". Nada com ele é gravado de volta. */
export const DB_ACCOUNT_ID = 'db';

export interface DbSpendRow {
  date: string;
  facebook_campaign_id: string | null;
  facebook_adset_id: string | null;
  facebook_ad_id: string | null;
  spend: number | string | null;
  impressions: number | null;
  clicks: number | null;
  conversions: number | null;
  link_clicks: number | null;
  landing_page_views: number | null;
  initiate_checkouts: number | null;
  purchase_value: number | string | null;
  campaigns: { name: string | null; status: string | null; objective: string | null } | null;
  ad_sets: { name: string | null; status: string | null } | null;
  ads: { name: string | null; status: string | null } | null;
}

interface Totals {
  spend: number;
  impressions: number;
  clicks: number;
  conversions: number;
  initiate_checkouts: number;
  meta_revenue: number;
}

const zero = (): Totals => ({ spend: 0, impressions: 0, clicks: 0, conversions: 0, initiate_checkouts: 0, meta_revenue: 0 });

function add(t: Totals, r: DbSpendRow) {
  t.spend += Number(r.spend) || 0;
  t.impressions += r.impressions || 0;
  t.clicks += r.clicks || 0;
  t.conversions += r.conversions || 0;
  t.initiate_checkouts += r.initiate_checkouts || 0;
  t.meta_revenue += Number(r.purchase_value) || 0;
}

const round2 = (v: number) => Math.round(v * 100) / 100;
const finish = (t: Totals): Totals => ({ ...t, spend: round2(t.spend), meta_revenue: round2(t.meta_revenue) });
/** A Graph devolve status em maiúsculas; o resto do serviço compara com 'active'. */
const fbStatus = (s: string | null | undefined) => (s ?? 'active').toUpperCase();

export function aggregateDbInsights(rows: DbSpendRow[]) {
  const campaigns = new Map<string, { meta: DbSpendRow['campaigns']; t: Totals }>();
  const adSets = new Map<string, { campaignId: string; meta: DbSpendRow['ad_sets']; t: Totals }>();
  const ads = new Map<string, { adSetId: string; campaignId: string; meta: DbSpendRow['ads']; t: Totals }>();
  const daily = new Map<string, { campaignId: string; date: string; t: Totals; link: number; lpv: number }>();

  for (const r of rows) {
    const c = r.facebook_campaign_id;
    if (!c) continue;

    const camp = campaigns.get(c) ?? { meta: r.campaigns, t: zero() };
    add(camp.t, r);
    campaigns.set(c, camp);

    if (r.facebook_adset_id) {
      const s = adSets.get(r.facebook_adset_id) ?? { campaignId: c, meta: r.ad_sets, t: zero() };
      add(s.t, r);
      adSets.set(r.facebook_adset_id, s);
    }

    if (r.facebook_ad_id) {
      const a = ads.get(r.facebook_ad_id) ?? { adSetId: r.facebook_adset_id ?? '', campaignId: c, meta: r.ads, t: zero() };
      add(a.t, r);
      ads.set(r.facebook_ad_id, a);
    }

    const dk = `${c}|${r.date}`;
    const d = daily.get(dk) ?? { campaignId: c, date: r.date, t: zero(), link: 0, lpv: 0 };
    add(d.t, r);
    d.link += r.link_clicks || 0;
    d.lpv += r.landing_page_views || 0;
    daily.set(dk, d);
  }

  return {
    campaigns: [...campaigns].map(([id, { meta, t }]) => ({
      facebook_campaign_id: id,
      ad_account_id: DB_ACCOUNT_ID,
      name: meta?.name ?? id,
      status: fbStatus(meta?.status),
      objective: meta?.objective ?? 'OUTCOME_SALES',
      daily_budget: null as number | null,
      lifetime_budget: null as number | null,
      ...finish(t),
    })),
    adSets: [...adSets].map(([id, { campaignId, meta, t }]) => ({
      facebookAdSetId: id,
      facebookCampaignId: campaignId,
      ad_account_id: DB_ACCOUNT_ID,
      name: meta?.name ?? id,
      status: fbStatus(meta?.status),
      daily_budget: null as number | null,
      lifetime_budget: null as number | null,
      ...finish(t),
    })),
    ads: [...ads].map(([id, { adSetId, campaignId, meta, t }]) => ({
      facebookAdId: id,
      facebookAdSetId: adSetId,
      facebookCampaignId: campaignId,
      ad_account_id: DB_ACCOUNT_ID,
      name: meta?.name ?? id,
      status: fbStatus(meta?.status),
      ...finish(t),
    })),
    daily: [...daily.values()].map(({ campaignId, date, t, link, lpv }) => {
      const spend = round2(t.spend);
      return {
        campaign_id: campaignId,
        facebook_campaign_id: campaignId,
        date,
        spend,
        impressions: t.impressions,
        clicks: t.clicks,
        conversions: t.conversions,
        cpc: t.clicks > 0 ? spend / t.clicks : 0,
        cpm: t.impressions > 0 ? (spend / t.impressions) * 1000 : 0,
        ctr: t.impressions > 0 ? (t.clicks / t.impressions) * 100 : 0,
        link_clicks: link,
        landing_page_views: lpv,
        initiate_checkouts: t.initiate_checkouts,
        purchase_value: round2(t.meta_revenue),
        facebook_connection_id: DB_ACCOUNT_ID,
      };
    }),
  };
}
