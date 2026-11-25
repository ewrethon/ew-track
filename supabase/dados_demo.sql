-- ============================================================
-- DADOS FICTÍCIOS para ver a Jornada do cliente funcionando
-- ============================================================
-- Cria uma área nova, "Demonstração (dados fictícios)", e põe tudo nela:
-- 3 campanhas (uma pausada há uma semana), 9 anúncios com gasto, impressões e
-- funil por dia, visitantes, sessões, eventos e vendas ligadas pelo indexador.
--
-- A área não tem conta do Facebook conectada: Campanhas, Dashboard e o funil
-- leem o gasto gravado aqui (daily_ad_spend) em vez da Graph API.
--
-- Se já rodou uma versão anterior: rode dados_demo_apagar.sql e depois este.
--
-- Nada entra nas suas áreas reais, e nada é enviado ao Meta (o envio de
-- Purchase acontece no webhook, e aqui não passa webhook nenhum).
--
-- Para apagar: supabase/dados_demo_apagar.sql
--
-- As datas são relativas a agora: 5 compras nas últimas horas e o resto nos
-- últimos 13 dias. No painel, troque para a área "Demonstração" e escolha
-- "Últimos 7 dias" ou "Últimos 30 dias" para ver tudo.
--
-- Dono da área: o usuário dono das áreas existentes. Se o banco tiver mais
-- de um usuário, troque NULL abaixo pelo seu e-mail.
-- ============================================================

DO $$
DECLARE
  v_email text := NULL;  -- ex.: 'voce@exemplo.com'
  v_user uuid;
  v_ws uuid;
  v_campaign_a uuid;
  v_campaign_b uuid;
  v_adset_a uuid;
  v_adset_b uuid;
  v_campaign_c uuid;
  v_adset_c uuid;

  -- Criativos: id do anúncio, nome, conjunto (1 = campanha A, 2 = B) e peso
  -- (quanto aparece nas jornadas).
  c_ids   text[] := ARRAY['120210000000000001','120210000000000002','120210000000000003',
                          '120210000000000004','120210000000000005','120210000000000006'];
  c_names text[] := ARRAY['Vídeo depoimento Maria','Carrossel antes e depois','Vídeo bastidores',
                          'Imagem oferta 50% off','Reels prova social','Vídeo aula gratuita'];
  c_set   int[]  := ARRAY[1,1,1,2,2,2];
  c_wght  int[]  := ARRAY[30,15,10,20,15,10];

  names text[] := ARRAY['Ana Souza','Bruno Lima','Carla Mendes','Diego Rocha','Eduarda Alves',
    'Felipe Costa','Gabriela Nunes','Henrique Dias','Isabela Martins','João Pereira','Karen Ribeiro',
    'Lucas Fernandes','Mariana Gomes','Nicolas Barbosa','Olívia Cardoso','Pedro Teixeira',
    'Rafaela Moreira','Samuel Araújo','Tatiane Correia','Vinícius Pinto','Yasmin Castro',
    'André Freitas','Beatriz Ramos','Caio Monteiro','Daniela Lopes','Enzo Batista','Fernanda Vieira',
    'Gustavo Rezende','Helena Duarte','Igor Campos'];
  devices text[] := ARRAY['mobile','mobile','mobile','desktop','tablet'];
  cities  text[] := ARRAY['São Paulo','Rio de Janeiro','Belo Horizonte','Curitiba','Salvador','Recife','Porto Alegre'];
  regions text[] := ARRAY['SP','RJ','MG','PR','BA','PE','RS'];

  i int; k int; n_touch int; pick int; acc int; r int; geo int; tot int;
  w int[] := ARRAY[0,0,0,0,0,0];
  v_vid text; v_sid text; v_dev text;
  v_sold timestamptz; v_start timestamptz; v_first timestamptz;
  v_creative int; v_last_creative int;
  v_direct boolean;
  v_order text; v_sale uuid; v_amount numeric; v_bump boolean;
  v_ad_internal uuid; v_adset uuid; v_camp uuid;
  v_pages int;

  -- Gasto diário médio (R$) e chance diária de a Meta marcar uma compra, por
  -- criativo. O 7º gastou e não vendeu; o 8º e o 9º são da campanha de
  -- lookalike, pausada há uma semana (só têm gasto nos dias 7 a 13 atrás).
  s_daily numeric[] := ARRAY[60, 45, 40, 35, 30, 25, 40, 55, 35];
  s_rate  numeric[] := ARRAY[0.75, 0.45, 0.45, 0.5, 0.35, 0.15, 0.1, 0.6, 0.3];
  d int; v_spend numeric; v_imp int; v_clicks int; v_conv int;
  v_link int; v_lpv int; v_ic int;
BEGIN
  PERFORM setseed(0.42);

  IF v_email IS NOT NULL THEN
    SELECT id INTO v_user FROM auth.users WHERE lower(email) = lower(v_email);
    IF v_user IS NULL THEN RAISE EXCEPTION 'Nenhum usuário com o e-mail %', v_email; END IF;
  ELSE
    IF (SELECT COUNT(DISTINCT user_id) FROM workspaces) <> 1 THEN
      RAISE EXCEPTION 'Há % usuários com áreas. Preencha v_email no topo do script.',
        (SELECT COUNT(DISTINCT user_id) FROM workspaces);
    END IF;
    SELECT user_id INTO v_user FROM workspaces LIMIT 1;
  END IF;

  IF EXISTS (SELECT 1 FROM workspaces WHERE user_id = v_user AND name = 'Demonstração (dados fictícios)') THEN
    RAISE EXCEPTION 'A área de demonstração já existe. Rode supabase/dados_demo_apagar.sql antes.';
  END IF;

  INSERT INTO workspaces (user_id, name) VALUES (v_user, 'Demonstração (dados fictícios)') RETURNING id INTO v_ws;

  -- Campanhas, conjuntos e anúncios — os nomes que a jornada mostra.
  INSERT INTO campaigns (user_id, workspace_id, name, status, objective) VALUES (v_user, v_ws, '[DEMO] Vendas — Público frio', 'active', 'OUTCOME_SALES') RETURNING id INTO v_campaign_a;
  INSERT INTO campaigns (user_id, workspace_id, name, status, objective) VALUES (v_user, v_ws, '[DEMO] Remarketing — Visitantes 30d', 'active', 'OUTCOME_SALES') RETURNING id INTO v_campaign_b;
  INSERT INTO campaigns (user_id, workspace_id, name, status, objective) VALUES (v_user, v_ws, '[DEMO] Lookalike compradores 1%', 'paused', 'OUTCOME_SALES') RETURNING id INTO v_campaign_c;
  INSERT INTO ad_sets (user_id, workspace_id, campaign_id, name) VALUES (v_user, v_ws, v_campaign_a, 'Interesses amplos') RETURNING id INTO v_adset_a;
  INSERT INTO ad_sets (user_id, workspace_id, campaign_id, name) VALUES (v_user, v_ws, v_campaign_b, 'Visitaram a página') RETURNING id INTO v_adset_b;
  INSERT INTO ad_sets (user_id, workspace_id, campaign_id, name, status) VALUES (v_user, v_ws, v_campaign_c, 'Lookalike 1% compradores', 'paused') RETURNING id INTO v_adset_c;
  FOR k IN 1..6 LOOP
    INSERT INTO ads (user_id, workspace_id, ad_set_id, facebook_ad_id, name, status)
    VALUES (v_user, v_ws, CASE WHEN c_set[k] = 1 THEN v_adset_a ELSE v_adset_b END, c_ids[k], c_names[k], 'active');
  END LOOP;

  -- ----------------------------------------------------------
  -- Compradores: 1 a 4 acessos antes da compra, a última visita é a do
  -- indexador (clicou no checkout e comprou).
  -- ----------------------------------------------------------
  FOR i IN 1..array_length(names, 1) LOOP
    v_vid := gen_random_uuid()::text;
    v_dev := devices[1 + floor(random() * 5)::int];
    geo := 1 + floor(random() * 7)::int;
    -- Os 5 primeiros compram nas últimas horas, para o filtro "Hoje" ter o que
    -- mostrar; os demais se espalham pelos últimos 13 dias.
    IF i <= 5 THEN
      v_sold := now() - make_interval(mins => 15 + floor(random() * 240)::int);
    ELSE
      v_sold := now() - make_interval(days => 1 + floor(random() * 12)::int, hours => floor(random() * 14)::int, mins => floor(random() * 60)::int);
    END IF;
    n_touch := CASE WHEN random() < 0.25 THEN 1 WHEN random() < 0.55 THEN 2 WHEN random() < 0.8 THEN 3 ELSE 4 END;
    v_first := NULL;
    v_last_creative := NULL;

    FOR k IN 1..n_touch LOOP
      -- Primeiro acesso até ~6 dias antes; os seguintes vão se aproximando da compra.
      IF k = n_touch THEN
        v_start := v_sold - make_interval(mins => 4 + floor(random() * 20)::int);
      ELSE
        v_start := v_sold - make_interval(hours => ((n_touch - k) * (6 + floor(random() * 40)))::int, mins => floor(random() * 60)::int);
      END IF;
      v_first := COALESCE(v_first, v_start);

      -- Às vezes a pessoa volta direto (sem criativo) — mais comum no meio da jornada.
      v_direct := k > 1 AND random() < 0.18;
      IF v_direct THEN
        v_creative := NULL;
      ELSE
        -- Remarketing (4, 5) aparece mais no fim da jornada; frio (1..3) no começo.
        tot := 0;
        FOR r IN 1..6 LOOP
          w[r] := c_wght[r] + CASE WHEN k > 1 AND c_set[r] = 2 THEN 12 WHEN k = 1 AND c_set[r] = 1 THEN 10 ELSE 0 END;
          tot := tot + w[r];
        END LOOP;
        pick := floor(random() * tot)::int;
        acc := 0;
        v_creative := 6;
        FOR r IN 1..6 LOOP
          acc := acc + w[r];
          IF pick < acc THEN v_creative := r; EXIT; END IF;
        END LOOP;
      END IF;

      v_sid := gen_random_uuid()::text;
      v_pages := CASE WHEN k = n_touch THEN 2 + floor(random() * 3)::int ELSE 1 + floor(random() * 3)::int END;

      INSERT INTO tracking_sessions (
        workspace_id, visitor_id, session_id, started_at, ended_at, duration_seconds,
        utm_source, utm_medium, utm_campaign, utm_content, utm_term, fbclid, ad_id,
        landing_page, referrer, user_agent, device_type, country, region, city,
        pageviews, had_checkout_click, checkout_clicked_at
      ) VALUES (
        v_ws, v_vid, v_sid, v_start,
        v_start + make_interval(secs => 40 + floor(random() * 600)::int),
        40 + floor(random() * 600)::int,
        CASE WHEN v_creative IS NULL THEN NULL ELSE 'facebook' END,
        CASE WHEN v_creative IS NULL THEN NULL ELSE 'cpc' END,
        CASE WHEN v_creative IS NULL THEN NULL WHEN c_set[v_creative] = 1 THEN 'vendas-publico-frio' ELSE 'remarketing-30d' END,
        CASE WHEN v_creative IS NULL THEN NULL ELSE 'demo|' || c_ids[v_creative] END,
        NULL,
        CASE WHEN v_creative IS NULL THEN NULL ELSE 'fb.demo.' || substr(md5(v_sid), 1, 16) END,
        CASE WHEN v_creative IS NULL THEN NULL ELSE c_ids[v_creative] END,
        'https://demo.exemplo.com.br/oferta',
        CASE WHEN v_creative IS NULL THEN NULL ELSE 'https://m.facebook.com/' END,
        'Mozilla/5.0 (demo)', v_dev, 'BR', regions[geo], cities[geo],
        v_pages, k = n_touch, CASE WHEN k = n_touch THEN v_sold - interval '2 minutes' END
      );

      INSERT INTO tracking_events (workspace_id, session_id, visitor_id, event_type, url, metadata, occurred_at)
      VALUES (v_ws, v_sid, v_vid, 'pageview', 'https://demo.exemplo.com.br/oferta', '{}'::jsonb, v_start);
      IF v_pages > 1 THEN
        INSERT INTO tracking_events (workspace_id, session_id, visitor_id, event_type, url, metadata, occurred_at)
        VALUES (v_ws, v_sid, v_vid, 'pageview', 'https://demo.exemplo.com.br/oferta/depoimentos', '{}'::jsonb, v_start + interval '90 seconds');
      END IF;

      IF v_creative IS NOT NULL THEN v_last_creative := v_creative; END IF;
    END LOOP;

    -- A última sessão do loop é a do indexador: checkout e venda.
    INSERT INTO tracking_events (workspace_id, session_id, visitor_id, event_type, url, metadata, occurred_at)
    VALUES (v_ws, v_sid, v_vid, 'checkout_click', 'https://demo.exemplo.com.br/oferta', '{}'::jsonb, v_sold - interval '2 minutes');

    INSERT INTO tracking_visitors (workspace_id, visitor_id, first_seen_at, last_seen_at, total_sessions, total_pageviews,
      first_utm_source, country, region, city, device_type)
    VALUES (v_ws, v_vid, v_first, v_sold, n_touch, n_touch * 2, 'facebook', 'BR', regions[geo], cities[geo], v_dev);

    -- Atribuição por UTM da venda: o criativo do último clique, como faria o webhook.
    v_ad_internal := NULL; v_adset := NULL; v_camp := NULL;
    IF v_last_creative IS NOT NULL THEN
      SELECT a.id, a.ad_set_id, s.campaign_id INTO v_ad_internal, v_adset, v_camp
      FROM ads a JOIN ad_sets s ON s.id = a.ad_set_id
      WHERE a.workspace_id = v_ws AND a.facebook_ad_id = c_ids[v_last_creative];
    END IF;

    v_order := 'DEMO-' || to_char(v_sold, 'YYYYMMDD') || '-' || lpad(i::text, 3, '0');
    v_amount := (ARRAY[97, 147, 197, 297])[1 + floor(random() * 4)::int];
    v_bump := random() < 0.3;

    INSERT INTO sales (
      user_id, workspace_id, external_id, order_external_id, is_order_bump, source,
      customer_name, customer_email, product_name, amount, currency, status, payment_method,
      utm_source, utm_medium, utm_campaign, utm_content,
      ad_id, ad_internal_id, ad_set_id, campaign_id,
      customer_state, customer_city, customer_country,
      metadata, sold_at, session_id, visitor_id, matched_session_at, match_method, checkout_source
    ) VALUES (
      v_user, v_ws, v_order, v_order, false, 'manual',
      names[i], 'demo' || i || '@exemplo.com', 'Curso Demonstração', v_amount, 'BRL', 'approved',
      (ARRAY['pix','credit_card','credit_card','boleto'])[1 + floor(random() * 4)::int],
      CASE WHEN v_last_creative IS NULL THEN NULL ELSE 'facebook' END,
      CASE WHEN v_last_creative IS NULL THEN NULL ELSE 'cpc' END,
      CASE WHEN v_last_creative IS NULL THEN NULL WHEN c_set[v_last_creative] = 1 THEN 'vendas-publico-frio' ELSE 'remarketing-30d' END,
      CASE WHEN v_last_creative IS NULL THEN NULL ELSE 'demo|' || c_ids[v_last_creative] END,
      CASE WHEN v_last_creative IS NULL THEN NULL ELSE c_ids[v_last_creative] END,
      v_ad_internal, v_adset, v_camp,
      regions[geo], cities[geo], 'BR',
      jsonb_build_object('tracking_ref', 'stl_' || v_sid, 'demo', true),
      v_sold, v_sid, v_vid, v_sold, 'sck', 'demo'
    ) RETURNING id INTO v_sale;

    UPDATE tracking_sessions SET sale_id = v_sale, matched_at = v_sold, match_method = 'sck'
    WHERE workspace_id = v_ws AND session_id = v_sid;

    IF v_bump THEN
      INSERT INTO sales (
        user_id, workspace_id, external_id, order_external_id, is_order_bump, source,
        customer_name, customer_email, product_name, amount, currency, status, payment_method,
        ad_internal_id, ad_set_id, campaign_id, metadata, sold_at, session_id, visitor_id,
        matched_session_at, match_method, checkout_source
      ) VALUES (
        v_user, v_ws, v_order || '-BUMP', v_order, true, 'manual',
        names[i], 'demo' || i || '@exemplo.com', 'Order bump: Checklist', 27, 'BRL', 'approved', 'credit_card',
        v_ad_internal, v_adset, v_camp, jsonb_build_object('demo', true), v_sold, v_sid, v_vid, v_sold, 'order', 'demo'
      );
    END IF;
  END LOOP;

  -- ----------------------------------------------------------
  -- Visitantes que não compraram, para o funil e a aba Eventos.
  -- ----------------------------------------------------------
  FOR i IN 1..220 LOOP
    v_vid := gen_random_uuid()::text;
    v_sid := gen_random_uuid()::text;
    v_dev := devices[1 + floor(random() * 5)::int];
    geo := 1 + floor(random() * 7)::int;
    v_start := now() - make_interval(days => floor(random() * 14)::int, hours => floor(random() * 23)::int, mins => floor(random() * 60)::int);
    v_creative := CASE WHEN random() < 0.15 THEN NULL ELSE 1 + floor(random() * 6)::int END;
    v_pages := CASE WHEN random() < 0.5 THEN 1 ELSE 2 END;

    INSERT INTO tracking_sessions (
      workspace_id, visitor_id, session_id, started_at, ended_at, duration_seconds,
      utm_source, utm_medium, utm_campaign, utm_content, ad_id,
      landing_page, referrer, user_agent, device_type, country, region, city,
      pageviews, had_checkout_click, checkout_clicked_at
    ) VALUES (
      v_ws, v_vid, v_sid, v_start, v_start + make_interval(secs => 5 + floor(random() * 300)::int), 5 + floor(random() * 300)::int,
      CASE WHEN v_creative IS NULL THEN NULL ELSE 'facebook' END,
      CASE WHEN v_creative IS NULL THEN NULL ELSE 'cpc' END,
      CASE WHEN v_creative IS NULL THEN NULL WHEN c_set[v_creative] = 1 THEN 'vendas-publico-frio' ELSE 'remarketing-30d' END,
      CASE WHEN v_creative IS NULL THEN NULL ELSE 'demo|' || c_ids[v_creative] END,
      CASE WHEN v_creative IS NULL THEN NULL ELSE c_ids[v_creative] END,
      'https://demo.exemplo.com.br/oferta',
      CASE WHEN v_creative IS NULL THEN 'https://www.google.com/' ELSE 'https://m.facebook.com/' END,
      'Mozilla/5.0 (demo)', v_dev, 'BR', regions[geo], cities[geo],
      v_pages, random() < 0.12, NULL
    );
    INSERT INTO tracking_events (workspace_id, session_id, visitor_id, event_type, url, metadata, occurred_at)
    VALUES (v_ws, v_sid, v_vid, 'pageview', 'https://demo.exemplo.com.br/oferta', '{}'::jsonb, v_start);
    INSERT INTO tracking_visitors (workspace_id, visitor_id, first_seen_at, last_seen_at, total_sessions, total_pageviews,
      country, region, city, device_type)
    VALUES (v_ws, v_vid, v_start, v_start, 1, v_pages, 'BR', regions[geo], cities[geo], v_dev);
  END LOOP;

  -- ----------------------------------------------------------
  -- O que a Meta reportaria: gasto, impressões e compras do pixel por
  -- anúncio e por dia (daily_ad_spend). O 7º criativo gastou e não vendeu.
  -- ----------------------------------------------------------
  INSERT INTO ads (user_id, workspace_id, ad_set_id, facebook_ad_id, name, status)
  VALUES (v_user, v_ws, v_adset_a, '120210000000000007', 'Imagem depoimento curto', 'active');
  INSERT INTO ads (user_id, workspace_id, ad_set_id, facebook_ad_id, name, status)
  VALUES (v_user, v_ws, v_adset_c, '120210000000000008', 'Vídeo unboxing', 'paused'),
         (v_user, v_ws, v_adset_c, '120210000000000009', 'Carrossel benefícios', 'paused');

  FOR k IN 1..9 LOOP
    SELECT a.id, a.ad_set_id, s.campaign_id INTO v_ad_internal, v_adset, v_camp
    FROM ads a JOIN ad_sets s ON s.id = a.ad_set_id
    WHERE a.workspace_id = v_ws AND a.facebook_ad_id = '12021000000000000' || k;

    FOR d IN 0..13 LOOP
      CONTINUE WHEN k >= 8 AND d < 7;  -- lookalike pausada há uma semana

      v_spend := round((s_daily[k] * (0.7 + random() * 0.6))::numeric, 2);
      v_imp := (v_spend * (30 + random() * 20))::int;          -- CPM entre R$ 20 e R$ 33
      v_clicks := (v_imp * (0.008 + random() * 0.012))::int;   -- CTR entre 0,8% e 2%
      v_conv := (random() < s_rate[k])::int + (random() < s_rate[k] / 3)::int;
      -- Funil: clique no link → página carregou → checkout iniciado → compra.
      v_link := (v_clicks * (0.75 + random() * 0.15))::int;
      v_lpv := (v_link * (0.6 + random() * 0.2))::int;
      v_ic := GREATEST(v_conv, (v_lpv * (0.08 + random() * 0.08))::int);

      INSERT INTO daily_ad_spend (
        user_id, workspace_id, campaign_id, ad_set_id, ad_id,
        facebook_campaign_id, facebook_adset_id, facebook_ad_id, date,
        spend, impressions, clicks, conversions, cpc, cpm, ctr, purchase_value,
        link_clicks, landing_page_views, initiate_checkouts
      ) VALUES (
        v_user, v_ws, v_camp, v_adset, v_ad_internal,
        'demo-' || v_camp, 'demo-' || v_adset, '12021000000000000' || k,
        (now() AT TIME ZONE 'America/Sao_Paulo')::date - d,
        v_spend, v_imp, v_clicks, v_conv,
        CASE WHEN v_clicks > 0 THEN round(v_spend / v_clicks, 4) ELSE 0 END,
        CASE WHEN v_imp > 0 THEN round(v_spend / v_imp * 1000, 4) ELSE 0 END,
        CASE WHEN v_imp > 0 THEN round(v_clicks::numeric / v_imp * 100, 4) ELSE 0 END,
        v_conv * 180,
        v_link, v_lpv, v_ic
      );
    END LOOP;
  END LOOP;

  RAISE NOTICE 'Área de demonstração criada: %', v_ws;
END;
$$;
