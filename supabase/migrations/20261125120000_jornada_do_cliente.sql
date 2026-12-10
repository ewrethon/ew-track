-- ============================================================
-- Jornada do cliente: por quais criativos o comprador passou
-- ============================================================
-- A venda volta pelo webhook com o indexador stl_<sessão>. A sessão diz quem é
-- o visitante (cookie _stl_vid, um por navegador). Com o visitante, dá para
-- juntar todas as visitas que ele fez antes de comprar e, em cada uma, o
-- criativo que o trouxe (ad_id da URL ou o id numérico no utm_content).
--
-- Esta função só junta os dados: pedido + visitas anteriores, cada uma com o
-- criativo e o nome do anúncio quando ele existe na conta sincronizada. A
-- conta do last click e da contribuição fica no backend
-- (JourneyAttribution), onde é testada.
--
-- Janela: visitas até p_lookback_days antes da compra. A visita apontada pelo
-- indexador entra sempre, mesmo se começou antes da janela.

CREATE OR REPLACE FUNCTION public.tracking_customer_journeys(
  p_user_id uuid,
  p_workspace_id uuid,
  p_from timestamptz,
  p_to timestamptz,
  p_lookback_days int DEFAULT 30,
  p_limit int DEFAULT 1000
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SET search_path = public
AS $$
DECLARE
  v_total_orders int;
  v_orders jsonb;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM workspaces WHERE id = p_workspace_id AND user_id = p_user_id) THEN
    RETURN NULL;
  END IF;

  -- Pedidos aprovados do período, contados como no Dashboard: uma compra com
  -- order bump é um pedido só, com o valor somado das linhas.
  WITH orders AS (
    SELECT
      COALESCE(s.order_external_id, s.id::text) AS order_key,
      MIN(s.sold_at) AS sold_at,
      SUM(s.amount) AS amount,
      COUNT(*) AS items,
      -- A linha principal (não order bump) dá o nome e o produto do pedido.
      (array_agg(s.customer_name ORDER BY s.is_order_bump, s.sold_at))[1] AS customer_name,
      (array_agg(s.product_name ORDER BY s.is_order_bump, s.sold_at))[1] AS product_name,
      (array_agg(s.visitor_id ORDER BY s.is_order_bump, s.sold_at) FILTER (WHERE s.visitor_id IS NOT NULL))[1] AS visitor_id,
      (array_agg(s.session_id ORDER BY s.is_order_bump, s.sold_at) FILTER (WHERE s.session_id IS NOT NULL))[1] AS session_id,
      (array_agg(s.match_method ORDER BY s.is_order_bump, s.sold_at) FILTER (WHERE s.session_id IS NOT NULL))[1] AS match_method
    FROM sales s
    WHERE s.workspace_id = p_workspace_id
      AND s.user_id = p_user_id
      AND s.status = 'approved'
      AND s.sold_at >= p_from
      AND s.sold_at < p_to
    GROUP BY 1
  ),
  matched AS (
    SELECT *
    FROM orders
    WHERE visitor_id IS NOT NULL
    ORDER BY sold_at DESC
    LIMIT GREATEST(1, LEAST(p_limit, 5000))
  ),
  touches AS (
    SELECT
      m.order_key,
      t.session_id,
      t.started_at,
      t.landing_page,
      t.referrer,
      t.utm_source,
      t.utm_campaign,
      t.utm_content,
      t.device_type,
      t.had_checkout_click,
      t.fbclid IS NOT NULL AS has_fbclid,
      t.gclid IS NOT NULL AS has_gclid,
      (t.session_id = m.session_id) AS is_purchase_session,
      -- O criativo da visita: ad_id da URL; senão o id numérico do anúncio
      -- dentro do utm_content ("vid34|120245519580910309"); senão o próprio
      -- utm_content, quando a campanha usa nomes em vez de ids.
      COALESCE(
        NULLIF(btrim(t.ad_id), ''),
        substring(t.utm_content FROM '(\d{6,})'),
        NULLIF(btrim(t.utm_content), '')
      ) AS creative_key
    FROM matched m
    JOIN tracking_sessions t
      ON t.workspace_id = p_workspace_id
     AND t.visitor_id = m.visitor_id
     AND t.started_at <= m.sold_at
     AND (
       t.started_at >= m.sold_at - make_interval(days => GREATEST(1, p_lookback_days))
       OR t.session_id = m.session_id
     )
  ),
  named AS (
    SELECT
      tc.*,
      ad.name AS ad_name,
      ad.campaign_name
    FROM touches tc
    LEFT JOIN LATERAL (
      SELECT a.name, c.name AS campaign_name
      FROM ads a
      LEFT JOIN ad_sets aset ON aset.id = a.ad_set_id
      LEFT JOIN campaigns c ON c.id = aset.campaign_id
      WHERE a.workspace_id = p_workspace_id
        AND a.facebook_ad_id = tc.creative_key
      ORDER BY a.updated_at DESC
      LIMIT 1
    ) ad ON tc.creative_key IS NOT NULL
  )
  SELECT COALESCE(jsonb_agg(
    jsonb_build_object(
      'order_key', m.order_key,
      'sold_at', m.sold_at,
      'amount', m.amount,
      'items', m.items,
      'customer_name', m.customer_name,
      'product_name', m.product_name,
      'visitor_id', m.visitor_id,
      'purchase_session_id', m.session_id,
      'match_method', m.match_method,
      'touches', COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'session_id', n.session_id,
          'started_at', n.started_at,
          'landing_page', n.landing_page,
          'referrer', n.referrer,
          'utm_source', n.utm_source,
          'utm_campaign', n.utm_campaign,
          'utm_content', n.utm_content,
          'device_type', n.device_type,
          'had_checkout_click', n.had_checkout_click,
          'has_fbclid', n.has_fbclid,
          'has_gclid', n.has_gclid,
          'is_purchase_session', n.is_purchase_session,
          'creative_key', n.creative_key,
          'ad_name', n.ad_name,
          'campaign_name', n.campaign_name
        ) ORDER BY n.started_at)
        FROM named n
        WHERE n.order_key = m.order_key
      ), '[]'::jsonb)
    ) ORDER BY m.sold_at DESC
  ), '[]'::jsonb)
  , (SELECT COUNT(*) FROM orders)
  INTO v_orders, v_total_orders
  FROM matched m;

  RETURN jsonb_build_object(
    'total_orders', v_total_orders,
    'orders', v_orders
  );
END;
$$;

REVOKE ALL ON FUNCTION public.tracking_customer_journeys(uuid, uuid, timestamptz, timestamptz, int, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.tracking_customer_journeys(uuid, uuid, timestamptz, timestamptz, int, int) TO service_role;

NOTIFY pgrst, 'reload schema';
