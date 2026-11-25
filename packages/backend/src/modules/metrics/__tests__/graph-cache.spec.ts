import { CacheService } from '../../../shared/services/cache.service';
import { LiveMetricsService } from '../live-metrics.service';

/**
 * Cache das respostas da Graph: a mesma consulta, na mesma versão da conexão,
 * não volta ao Facebook; depois da sincronização (updated_at novo) volta.
 */
describe('LiveMetricsService — cache da Graph API', () => {
  const page = { data: [{ id: 'c1' }], paging: {} };
  let fetchMock: jest.Mock;
  let service: any;

  beforeEach(() => {
    fetchMock = jest.fn().mockResolvedValue({ json: async () => page });
    (global as any).fetch = fetchMock;
    service = new LiveMetricsService({} as any, {} as any, {} as any, new CacheService());
  });

  const url = (token: string) => `https://graph.facebook.com/v1/act_1/campaigns?fields=id&access_token=${token}`;
  const conn = (version: string) => ({ id: 'conn', access_token: 'x', ad_account_id: 'act_1', version });

  it('a segunda chamada igual não vai ao Facebook, nem com token renovado', async () => {
    expect(await service.fetchAllPages(url('tok-a'), 'campaigns', conn('v1'))).toEqual([{ id: 'c1' }]);
    expect(await service.fetchAllPages(url('tok-b'), 'campaigns', conn('v1'))).toEqual([{ id: 'c1' }]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('depois da sincronização (versão nova) busca de novo', async () => {
    await service.fetchAllPages(url('tok'), 'campaigns', conn('v1'));
    await service.fetchAllPages(url('tok'), 'campaigns', conn('v2'));
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it('erro do Facebook não fica no cache', async () => {
    fetchMock.mockResolvedValueOnce({ json: async () => ({ error: { message: 'Invalid token', code: 190 } }) });
    await expect(service.fetchAllPages(url('tok'), 'campaigns', conn('v1'))).rejects.toThrow('Invalid token');
    expect(await service.fetchAllPages(url('tok'), 'campaigns', conn('v1'))).toEqual([{ id: 'c1' }]);
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });
});
