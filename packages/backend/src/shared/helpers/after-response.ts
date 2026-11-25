import { waitUntil } from '@vercel/functions';

/**
 * Espera `main` e deixa `later` terminar depois da resposta.
 *
 * Na Vercel a função congela assim que responde; `waitUntil` a mantém viva
 * até `later` acabar, sem segurar a resposta. Fora da Vercel (local, testes)
 * não existe esse congelamento, e esperar tudo deixa o comportamento
 * previsível.
 *
 * Todas as promessas já estão rodando quando chegam aqui, em paralelo. Erro
 * em `later` só é registrado: não derruba a resposta nem vira rejeição solta.
 */
export async function runAfterResponse<T>(
  main: Promise<T>,
  later: Promise<unknown>[],
  onLaterError: (err: any) => void,
): Promise<T> {
  const background = Promise.all(later.map((p) => p.catch(onLaterError)));

  if (process.env.VERCEL) {
    waitUntil(background);
    return main;
  }

  const [result] = await Promise.all([main, background]);
  return result;
}
