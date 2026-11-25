import { CacheService } from '../../../shared/services/cache.service';
import { aggregateDbInsights, DB_ACCOUNT_ID, DbSpendRow } from '../db-insights';
import { LiveMetricsService } from '../live-metrics.service';

const row = (over: Partial<DbSpendRow>): DbSpendRow => ({
  date: '2026-11-20',
  facebook_campaign_id: 'demo-c1',
  facebook_adset_id: 'demo-s1',
  facebook_ad_id: '1001',
  spend: '10.10',
  impressions: 100,
  clicks: 5,
  conversions: 1,
  link_clicks: 4,
  landing_page_views: 3,
  initiate_checkouts: 2,
  purchase_value: '180',
  campaigns: { name: 'Campanha 1', status: 'paused', objective: null },
  ad_sets: { name: 'Conjunto 1', status: 'active' },
  ads: { name: 'Anúncio 1', status: 'active' },
  ...over,
});

describe('aggregateDbInsights', () => {
  it('soma por campanha, conjunto, anúncio e dia, no formato da Graph', () => {
    const r = aggregateDbInsights([
      row({}),
      row({ date: '2026-11-21', spend: 20.2 }),
      row({ facebook_ad_id: '1002', ads: { name: 'Anúncio 2', status: 'paused' } }),
    ]);

    expect(r.campaigns).toEqual([
      expect.objectContaining({
        facebook_campaign_id: 'demo-c1',
        ad_account_id: DB_ACCOUNT_ID,
        name: 'Campanha 1',
        status: 'PAUSED',
        objective: 'OUTCOME_SALES',
        spend: 40.4,
        impressions: 300,
        conversions: 3,
        initiate_checkouts: 6,
        meta_revenue: 540,
      }),
    ]);
    expect(r.adSets).toHaveLength(1);
    expect(r.ads.map((a) => [a.facebookAdId, a.facebookCampaignId, a.status])).toEqual([
      ['1001', 'demo-c1', 'ACTIVE'],
      ['1002', 'demo-c1', 'PAUSED'],
    ]);
    expect(r.daily.map((d) => [d.date, d.spend, d.link_clicks, d.landing_page_views])).toEqual([
      ['2026-11-20', 20.2, 8, 6],
      ['2026-11-21', 20.2, 4, 3],
    ]);
  });

  it('ignora linha sem campanha', () => {
    expect(aggregateDbInsights([row({ facebook_campaign_id: null })]).campaigns).toEqual([]);
  });
});

describe('LiveMetricsService sem conexão com o Facebook', () => {
  function serviceWith(tables: Record<string, any[]>) {
    const from = (table: string) => {
      const b: any = {};
      for (const m of ['select', 'eq', 'gte', 'lte', 'limit']) b[m] = () => b;
      b.then = (ok: any) => Promise.resolve({ data: tables[table] ?? [], error: null }).then(ok);
      return b;
    };
    const supabase = { getClient: () => ({ from }) };
    const encryption = { decryptIfNeeded: (v: string) => v };
    return new LiveMetricsService(supabase as any, encryption as any, {} as any, new CacheService()) as any;
  }

  it('com gasto gravado, o banco vira a fonte', async () => {
    const svc = serviceWith({ facebook_connections: [], daily_ad_spend: [{ id: 'x' }] });
    const conns = await svc.getActiveConnections('u', 'ws');
    expect(conns).toEqual([expect.objectContaining({ source: 'db', ad_account_id: DB_ACCOUNT_ID, workspaceId: 'ws' })]);
  });

  it('sem gasto gravado, continua sem conexão', async () => {
    const svc = serviceWith({ facebook_connections: [], daily_ad_spend: [] });
    expect(await svc.getActiveConnections('u', 'ws')).toEqual([]);
  });

  it('o que veio do banco não é gravado de volta', () => {
    const svc = serviceWith({});
    const persist = jest.spyOn(svc, 'doPersistFacebookData').mockResolvedValue(undefined);
    svc.persistFacebookData('u', 'ws', {
      campaigns: aggregateDbInsights([row({})]).campaigns,
      since: '2026-11-20',
      until: '2026-11-20',
    });
    expect(persist).not.toHaveBeenCalled();
  });
});
