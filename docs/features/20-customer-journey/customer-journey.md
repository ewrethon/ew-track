# Jornada do Cliente

> **Pagina:** `packages/frontend/src/pages/CustomerJourney.tsx` (`/journey`, "Jornada do cliente" na sidebar)
> **Backend:** `GET /api/tracking/customer-journeys` → `TrackingService.getCustomerJourneys` → `journey-attribution.ts`
> **Banco:** `supabase/migrations/20261125120000_jornada_do_cliente.sql` (`tracking_customer_journeys`) e `20261125130000_jornada_gasto_criativo.sql` (`tracking_creative_spend`)
> **Ultima atualizacao:** 2026-11-25
>
> **Antes de funcionar:** rodar a migration no SQL Editor do Supabase e fazer o deploy.

## 1. Proposito

Mostrar, para cada comprador do periodo, por quais criativos ele passou antes de comprar (dia e horario de cada acesso), qual criativo levou a venda e quanto cada criativo vendeu sozinho ou ajudou a vender.

## 2. Como a pessoa e identificada

O indexador `stl_<sessao>` volta no webhook da venda e liga a venda a sessao (`sales.session_id`). A sessao tem o `visitor_id` (cookie `_stl_vid`, um por navegador, 1 ano). Todas as sessoes desse visitante ate 30 dias antes da compra formam a jornada. A sessao do indexador entra sempre, mesmo se comecou antes da janela.

Vendas casadas por `fbclid` ou `utm_exact` tambem entram, e a tela mostra como a pessoa foi identificada.

## 3. Criativo de cada acesso

Na ordem: `ad_id` da URL; senao o id numerico (6+ digitos) dentro do `utm_content`; senao o proprio `utm_content`. O nome vem de `ads.facebook_ad_id` na area, com a campanha. Sem nada disso, o acesso e "sem criativo" (direto, organico, referencia).

## 4. Regras de credito (por pedido)

| Regra | Definicao |
|---|---|
| Last click | Criativo da sessao do indexador. Se ela nao tem criativo, o ultimo criativo visto antes dela |
| Ajudou (assistencia) | Cada outro criativo distinto da jornada recebe a venda inteira como assistencia |
| Ja tinha visto | O criativo do last click visto antes: nao conta como assistencia |
| Contribuicao (linear) | Valor do pedido dividido igualmente entre os criativos distintos da jornada. Soma o faturamento rastreado |

## 4.1 Colunas da tabela de criativos

| Coluna | De onde vem |
|---|---|
| Impressoes, Gasto | `daily_ad_spend` do anuncio (`facebook_ad_id`) nas datas do periodo (calendario de Sao Paulo) |
| Vendeu (last click) | Receita e pedidos em que o criativo foi o last click |
| Contribuiu para venda | Receita e pedidos de outros criativos em que este apareceu antes (assistencia) |
| Vendas na Meta | `daily_ad_spend.conversions`: compras que o pixel atribuiu ao anuncio |
| ROAS last click | Vendeu ÷ gasto |
| ROAS total | (Vendeu + contribuiu) ÷ gasto. A mesma venda conta para todos os criativos da jornada: os ROAS totais nao se somam |

Sem gasto sincronizado, os ROAS ficam "—" (indefinido, nao zero). Anuncio que gastou e nao aparece em nenhuma jornada entra na tabela com vendas zero e ROAS 0.

Pedido = `DISTINCT order_external_id` com o valor somado das linhas (order bumps), so `approved`, como no Dashboard.

## 5. Limites

- Ate 1000 pedidos rastreados por consulta (os mais recentes).
- Cookie bloqueado ou outro navegador/aparelho = outro visitante: a jornada so enxerga o que aconteceu no navegador que comprou.
- Sessoes sem venda saem pela retencao depois de 90 dias. Como a jornada olha 30 dias antes da compra, nada que ela usa e apagado.

## 6. Testes

- `tracking/__tests__/journey-attribution.spec.ts` — last click, assistencia, repeticao, jornada sem criativo, soma por criativo.
- A funcao SQL foi exercitada em PGlite: order bump somado, reembolso fora, sessao depois da compra fora, sessao fora da janela fora, dono errado → `null`.
