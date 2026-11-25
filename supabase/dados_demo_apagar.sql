-- ============================================================
-- Apaga os DADOS FICTÍCIOS criados por supabase/dados_demo.sql
-- ============================================================
-- Remove só a área "Demonstração (dados fictícios)" e tudo o que está nela.
-- As suas áreas reais não são tocadas.

DO $$
DECLARE
  v_ws uuid;
  t record;
BEGIN
  FOR v_ws IN SELECT id FROM workspaces WHERE name = 'Demonstração (dados fictícios)' LOOP
    -- Vendas primeiro: apontam para os anúncios.
    DELETE FROM sales WHERE workspace_id = v_ws;
    DELETE FROM tracking_events WHERE workspace_id = v_ws;
    DELETE FROM tracking_sessions WHERE workspace_id = v_ws;
    DELETE FROM tracking_visitors WHERE workspace_id = v_ws;
    DELETE FROM ads WHERE workspace_id = v_ws;
    DELETE FROM ad_sets WHERE workspace_id = v_ws;
    DELETE FROM campaigns WHERE workspace_id = v_ws;

    -- Qualquer outra tabela com workspace_id (o painel pode ter criado algo
    -- ao abrir a área, como configurações).
    FOR t IN
      SELECT c.table_name
      FROM information_schema.columns c
      JOIN information_schema.tables tb
        ON tb.table_schema = c.table_schema AND tb.table_name = c.table_name AND tb.table_type = 'BASE TABLE'
      WHERE c.table_schema = 'public' AND c.column_name = 'workspace_id' AND c.table_name <> 'workspaces'
    LOOP
      EXECUTE format('DELETE FROM public.%I WHERE workspace_id = $1', t.table_name) USING v_ws;
    END LOOP;

    DELETE FROM workspaces WHERE id = v_ws;
    RAISE NOTICE 'Área de demonstração apagada: %', v_ws;
  END LOOP;
END;
$$;
