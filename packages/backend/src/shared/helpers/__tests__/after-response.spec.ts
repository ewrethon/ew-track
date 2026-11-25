const waitUntil = jest.fn();
jest.mock('@vercel/functions', () => ({ waitUntil: (p: Promise<unknown>) => waitUntil(p) }));

import { runAfterResponse } from '../after-response';

describe('runAfterResponse', () => {
  const env = process.env.VERCEL;
  afterEach(() => {
    if (env === undefined) delete process.env.VERCEL;
    else process.env.VERCEL = env;
    waitUntil.mockReset();
  });

  it('na Vercel, responde sem esperar o que vem depois e entrega ao waitUntil', async () => {
    process.env.VERCEL = '1';
    let release!: () => void;
    const slow = new Promise<void>((r) => (release = r));

    await expect(runAfterResponse(Promise.resolve('ok'), [slow], jest.fn())).resolves.toBe('ok');
    expect(waitUntil).toHaveBeenCalledTimes(1);
    release();
  });

  it('fora da Vercel, espera tudo', async () => {
    delete process.env.VERCEL;
    const done: string[] = [];
    const later = new Promise<void>((r) => setTimeout(() => { done.push('later'); r(); }, 5));

    await runAfterResponse(Promise.resolve('ok'), [later], jest.fn());
    expect(done).toEqual(['later']);
    expect(waitUntil).not.toHaveBeenCalled();
  });

  it('erro no que vem depois só é registrado', async () => {
    delete process.env.VERCEL;
    const onError = jest.fn();
    await expect(runAfterResponse(Promise.resolve(1), [Promise.reject(new Error('meta fora'))], onError)).resolves.toBe(1);
    expect(onError).toHaveBeenCalledWith(expect.objectContaining({ message: 'meta fora' }));
  });
});
