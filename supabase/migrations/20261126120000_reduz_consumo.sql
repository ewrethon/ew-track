-- ============================================================================
-- Reduz o consumo do banco: retenção mais curta, limpeza das tabelas que
-- cresciam sem limite e um índice a menos na gravação de cada visita.
--
-- Rodar no SQL Editor do Supabase. Pode rodar de novo sem efeito colateral.
-- ============================================================================

-- 1. Índice que ninguém lê -------------------------------------------------
-- tracking_visitors.last_seen_at muda a cada /collect. Com esse índice,
-- toda visita reescrevia a linha e os 3 índices; sem ele, o Postgres faz
-- HOT update (só a linha). Nenhuma consulta do sistema ordena ou filtra por
-- last_seen_at.
DROP INDEX IF EXISTS public.idx_tracking_visitors_workspace_last_seen;

-- 2. Cron quebrado ----------------------------------------------------------
-- 'gtm-events-retention' apaga de gtm_events, tabela que já não existe:
-- falhava toda madrugada e enchia cron.job_run_details de erro.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'gtm-events-retention') THEN
    PERFORM cron.unschedule('gtm-events-retention');
  END IF;
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron indisponivel (%).', SQLERRM;
END;
$$;

-- 3. Retenção ---------------------------------------------------------------
-- Antes: eventos 90 dias, sessões sem venda 1 ano, o resto para sempre.
--
--   tracking_events             30 dias. A jornada do cliente usa as
--                               sessões (30 dias antes da compra), não os
--                               eventos.
--   tracking_sessions sem venda 90 dias. As que viraram venda ficam.
--   tracking_visitors           sem nenhuma sessão restante e sem visita há
--                               90 dias.
--   capi_events                 10 dias (igual a antes).
--   sync_logs, processing_jobs  30 dias.
--   automation_rule_executions  90 dias (histórico das regras na tela).
--   webhook_queue               legado, nada grava mais nela: some o que
--                               terminou ou tem mais de 30 dias.
--   cron.job_run_details        7 dias (log do próprio pg_cron).
--
-- cron.schedule atualiza o job pelo nome.
DO $$
BEGIN
  CREATE EXTENSION IF NOT EXISTS pg_cron;
  PERFORM cron.schedule(
    'tracking-retention',
    '30 4 * * *',
    $job$
      DELETE FROM public.tracking_events WHERE occurred_at < now() - interval '30 days';
      UPDATE public.tracking_sessions SET ip_address = NULL
        WHERE ip_address IS NOT NULL AND started_at < now() - interval '90 days';
      DELETE FROM public.tracking_sessions WHERE sale_id IS NULL AND started_at < now() - interval '90 days';
      DELETE FROM public.tracking_visitors v
        WHERE v.last_seen_at < now() - interval '90 days'
          AND NOT EXISTS (
            SELECT 1 FROM public.tracking_sessions s
            WHERE s.workspace_id = v.workspace_id AND s.visitor_id = v.visitor_id
          );
      DELETE FROM public.capi_events WHERE created_at < now() - interval '10 days';
      DELETE FROM public.sync_logs WHERE created_at < now() - interval '30 days';
      DELETE FROM public.processing_jobs WHERE created_at < now() - interval '30 days';
      DELETE FROM public.automation_rule_executions WHERE executed_at < now() - interval '90 days';
      DELETE FROM public.webhook_queue
        WHERE status = 'completed' OR created_at < now() - interval '30 days';
      DELETE FROM cron.job_run_details WHERE end_time < now() - interval '7 days';
    $job$
  );
EXCEPTION WHEN OTHERS THEN
  RAISE NOTICE 'pg_cron indisponivel, expurgo nao agendado (%).', SQLERRM;
END;
$$;

-- 4. Resumo da CAPI agrupado no banco --------------------------------------
-- A tela de envios da CAPI se atualiza sozinha e, a cada vez, trazia até
-- 10 mil linhas das últimas 24h só para contar enviados e falhos por evento.
-- Agora vêm poucas linhas já contadas.
CREATE OR REPLACE FUNCTION public.capi_events_summary(p_workspace_id uuid, p_since timestamptz)
RETURNS TABLE (event_name text, status text, total bigint)
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT e.event_name, e.status, count(*)
  FROM public.capi_events e
  WHERE e.workspace_id = p_workspace_id
    AND e.created_at >= p_since
  GROUP BY e.event_name, e.status;
$$;

REVOKE ALL ON FUNCTION public.capi_events_summary(uuid, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.capi_events_summary(uuid, timestamptz) TO service_role;

-- 5. Limpa já, sem esperar a madrugada ------------------------------------
DELETE FROM public.tracking_events WHERE occurred_at < now() - interval '30 days';
DELETE FROM public.tracking_sessions WHERE sale_id IS NULL AND started_at < now() - interval '90 days';
DELETE FROM public.tracking_visitors v
  WHERE v.last_seen_at < now() - interval '90 days'
    AND NOT EXISTS (
      SELECT 1 FROM public.tracking_sessions s
      WHERE s.workspace_id = v.workspace_id AND s.visitor_id = v.visitor_id
    );
DELETE FROM public.sync_logs WHERE created_at < now() - interval '30 days';
DELETE FROM public.processing_jobs WHERE created_at < now() - interval '30 days';
DELETE FROM public.automation_rule_executions WHERE executed_at < now() - interval '90 days';
DELETE FROM public.webhook_queue
  WHERE status = 'completed' OR created_at < now() - interval '30 days';

-- O espaço apagado volta a ser usado pelo próprio Postgres nas próximas
-- gravações (autovacuum). Para acelerar, rodar depois, fora desta migração:
--   VACUUM (ANALYZE) public.tracking_events, public.tracking_sessions,
--                    public.tracking_visitors;
-- Não usar VACUUM FULL com o site recebendo visitas: ele trava a tabela.
