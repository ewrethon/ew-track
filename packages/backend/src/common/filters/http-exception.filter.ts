import { ExceptionFilter, Catch, ArgumentsHost, HttpException, HttpStatus, Logger } from '@nestjs/common';
import { FastifyReply } from 'fastify';

@Catch()
export class AllExceptionsFilter implements ExceptionFilter {
  private readonly logger = new Logger(AllExceptionsFilter.name);

  catch(exception: unknown, host: ArgumentsHost) {
    const ctx = host.switchToHttp();
    const reply = ctx.getResponse<FastifyReply>();
    let status = HttpStatus.INTERNAL_SERVER_ERROR;
    let message = 'Internal server error';

    if (exception instanceof HttpException) {
      status = exception.getStatus();
      const response = exception.getResponse();
      message = typeof response === 'string' ? response : (response as any).message || message;
    } else if (isDatabaseError(exception)) {
      // Erro do Supabase (PostgrestError). Ele estende Error, então precisa vir
      // ANTES do ramo genérico, senão vira "Internal server error" sem pista.
      // A mensagem do Postgres diz o que falta no banco (tabela, coluna,
      // índice), e é exatamente o que quem instala o painel precisa ver.
      this.logger.error(
        `Database error ${exception.code ?? ''}: ${exception.message}` +
          (exception.details ? ` | ${exception.details}` : '') +
          (exception.hint ? ` | hint: ${exception.hint}` : ''),
      );
      message = `Erro no banco: ${exception.message}${exception.code ? ` (código ${exception.code})` : ''}`;
    } else if (exception instanceof Error) {
      // Log full error server-side, return generic message to client
      this.logger.error(`Unhandled exception: ${exception.message}`, exception.stack);
    } else {
      this.logger.error(`Unhandled exception: ${JSON.stringify(exception)}`);
    }

    reply.status(status).send({ error: message, statusCode: status });
  }
}

type DatabaseError = { message: string; code?: string; details?: string; hint?: string };

function isDatabaseError(e: unknown): e is DatabaseError {
  // PostgrestError sempre traz `code` (do Postgres, ex. 42P01, ou do
  // PostgREST, ex. PGRST116) junto de `details` e `hint`.
  return (
    typeof e === 'object' &&
    e !== null &&
    typeof (e as any).message === 'string' &&
    typeof (e as any).code === 'string' &&
    'details' in e
  );
}
