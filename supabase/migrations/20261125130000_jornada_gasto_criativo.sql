-- ============================================================
-- Jornada do cliente: impressões, gasto e compras da Meta por criativo
-- ============================================================
-- A tabela de criativos da Jornada junta o que a pessoa fez (last click e
-- contribuição, pelo indexador) com o que a Meta reporta do anúncio no
-- período: impressões, gasto e compras marcadas pelo pixel (conversions).
-- Daí saem o ROAS last click e o ROAS total.
--
-- Soma por facebook_ad_id, dentro da área, nas datas do calendário de São
-- Paulo (é assim que daily_ad_spend.date é gravado).

CREATE OR REPLACE FUNCTION public.tracking_creative_spend(
  p_user_id uuid,
  p_workspace_id uuid,
  p_from timestamptz,
  p_to timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_rows jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM workspaces WHERE id = p_workspace_id AND user_id = p_user_id) THEN
    RETURN NULL;
  END IF;

  WITH spend AS (
    SELECT
      d.facebook_ad_id,
      SUM(d.impressions)::bigint AS impressions,
      SUM(d.spend) AS spend,
      SUM(d.conversions)::bigint AS meta_purchases
    FROM daily_ad_spend d
    WHERE d.workspace_id = p_workspace_id
      AND d.facebook_ad_id IS NOT NULL
      AND d.date >= (p_from AT TIME ZONE 'America/Sao_Paulo')::date
      AND d.date < ((p_to - interval '1 microsecond') AT TIME ZONE 'America/Sao_Paulo')::date + 1
    GROUP BY d.facebook_ad_id
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'facebook_ad_id', s.facebook_ad_id,
    'impressions', s.impressions,
    'spend', s.spend,
    'meta_purchases', s.meta_purchases,
    'ad_name', ad.name,
    'campaign_name', ad.campaign_name
  )), '[]'::jsonb)
  INTO v_rows
  FROM spend s
  LEFT JOIN LATERAL (
    SELECT a.name, c.name AS campaign_name
    FROM ads a
    LEFT JOIN ad_sets aset ON aset.id = a.ad_set_id
    LEFT JOIN campaigns c ON c.id = aset.campaign_id
    WHERE a.workspace_id = p_workspace_id AND a.facebook_ad_id = s.facebook_ad_id
    ORDER BY a.updated_at DESC
    LIMIT 1
  ) ad ON true;

  RETURN v_rows;
END;
$$;

REVOKE ALL ON FUNCTION public.tracking_creative_spend(uuid, uuid, timestamptz, timestamptz) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tracking_creative_spend(uuid, uuid, timestamptz, timestamptz) TO service_role;

NOTIFY pgrst, 'reload schema';
