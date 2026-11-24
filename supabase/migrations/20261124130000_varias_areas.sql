-- ============================================================
-- Várias áreas por usuário
-- ============================================================
-- A simplificação de 2026-08-16 travou uma área por usuário
-- (idx_workspaces_one_per_user). O painel volta a deixar criar quantas áreas
-- quiser, para separar produtos ou negócios. O cadastro continua criando a
-- primeira ("Principal") sozinho.
--
-- Uma mesma conta de anúncio continua em uma área só por usuário
-- (idx_facebook_connections_user_account): ela fica na área em que foi
-- conectada primeiro.

DROP INDEX IF EXISTS public.idx_workspaces_one_per_user;

NOTIFY pgrst, 'reload schema';
