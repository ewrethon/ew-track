-- ============================================================
-- Permissões das tabelas para a API do Supabase
-- ============================================================
-- Até aqui o schema dependia de o Supabase dar GRANT sozinho em toda tabela
-- criada no schema public. Projetos novos deixaram de fazer isso: a tabela é
-- criada, mas a API não tem permissão de ler. O backend (service_role) leva
-- "permission denied for table workspaces" e o painel fica sem área.
--
-- Este arquivo dá as permissões explicitamente. Num projeto antigo, que já as
-- tinha, rodar de novo não muda nada.

-- O backend usa a service_role para tudo: ela precisa de todas as tabelas.
GRANT USAGE ON SCHEMA public TO service_role, authenticated, anon;
GRANT ALL ON ALL TABLES    IN SCHEMA public TO service_role;
GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO service_role;
GRANT ALL ON ALL ROUTINES  IN SCHEMA public TO service_role;

-- O usuário logado (o navegador lê o próprio perfil direto) recebe acesso só às
-- tabelas com RLS ligado: é a RLS que limita cada um às próprias linhas. Tabela
-- sem RLS fica só com o backend.
DO $$
DECLARE
  t record;
BEGIN
  FOR t IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')
      AND c.relrowsecurity
  LOOP
    EXECUTE format(
      'GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated',
      t.relname
    );
  END LOOP;
END;
$$;

-- Tabelas criadas por migrations futuras já nascem acessíveis ao backend.
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES    TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO service_role;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON ROUTINES  TO service_role;

-- Avisa a API para recarregar o cache do schema na hora.
NOTIFY pgrst, 'reload schema';
