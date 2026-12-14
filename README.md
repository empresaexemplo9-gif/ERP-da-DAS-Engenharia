# ERP da DAS Engenharia

Sistema de gestão de obras rodoviárias. Cada fato é lançado uma única vez e alimenta o resto:
obra + mês de competência + serviço + centro de custo.

## O que esta versão faz

| Módulo | Tela | Entregue |
|---|---|---|
| M0 Cadastros | Cadastros, Usuários e acessos | Obras, 16 serviços, 48 centros de custo (CC0001–CC0048) com grupo, insumos, fornecedores, funções, frota, perfis por obra |
| Contrato | Contrato e RPFO | Itens com preço inicial, revisões versionadas, quantidade vigente = última revisão aprovada pelo cliente |
| M1 Planejamento | Planejamento | Versões, plano de ataque, recursos por dia / unidade / mês com CC, distribuição mensal, resumo por CC, comparação de versões, aprovação do diretor e congelamento |
| M2 Produção | Produção diária | Lançamento por item, frente e estaca; cálculo por dimensões; mês previsto de medição |
| M3 Equipamentos | Equipamentos e diesel | Apontamento de horas e diesel, consumo real × padrão, medição mensal (próprio e alugado) gerando custo |
| M4 Compras | Compras e NF | NF com anexo obrigatório, itens por serviço e CC, parcelas, aprovação engenheiro → diretor, programação e pagamento |
| M6 Medições | Medição do cliente | Prévia e medição aprovada com NF; executado × medido × aguardando medição × a executar |
| M7 Fechamento | Fechamento mensal (RD) | Realizado × Projetado I × Projetado II por serviço → grupo → CC, lançamentos de origem, justificativas, fechamento e reabertura |
| M8 Projeção | Projeção anual | Meses fechados vêm do realizado; versões salvas são imutáveis; diferença para a anterior |
| Transversal | Auditoria | Quem, quando, valor anterior e novo, motivo |

## Regras garantidas no banco (não só na tela)

- Planejamento aprovado não pode ser alterado nem excluído, por nenhum perfil.
- Mês fechado não aceita lançamento nem alteração; só o diretor, com justificativa registrada.
- Situação de compra, planejamento, medição e projeção só muda pelo fluxo de aprovação.
- Exclusão de compra é lógica (cancelamento com motivo).
- Cada usuário só vê as obras liberadas e o que o perfil usa (RLS). Conta nova fica pendente até o diretor liberar.

## Ainda não faz (próximas fases)

Folha oficial e ponto (M5), checklist de equipamento com validação por e-mail, estoque físico, reajustamento por
índice, impostos por município (M9), financeiro completo (M10), contábil (M11), importação de XML de NF-e e exportação Excel.
A folha entra hoje como lançamento resumido em “Folha, terceiros e caixa”.

Simplificações que precisam de validação do diretor:

- **Projetado I** mostra o custo de 30 dias do planejamento; a análise de preço recurso a recurso ainda não existe.
- **Justificativa** é exigida quando o desvio passa do limite em R$ **e** em % (padrão R$ 1.000 e 5%, editável por obra).
- **Grupo (GCC) de cada CC** é uma sugestão inicial.
- **Projeção**: os meses futuros são digitados pelo engenheiro (pré-preenchidos pelo planejamento ou pela projeção anterior).

## Estrutura

- `supabase/migrations/` – esquema, regras, permissões e carga inicial (Postgres / Supabase).
- `tests/aceite.sql` – teste de aceite reproduzível sobre a obra fictícia `DEMO-001`.
- `src/` – aplicação web (React + Vite).

## Rodar localmente

```bash
npm install
```

```bash
VITE_SUPABASE_URL=https://SEU-PROJETO.supabase.co VITE_SUPABASE_KEY=sb_publishable_... npm run dev
```

## Primeiro acesso

O primeiro usuário que criar conta vira diretor. Os demais ficam pendentes até o diretor definir perfil e obras em
“Usuários e acessos”.

## Dados

A obra `DEMO-001` é fictícia (contrato de 100 un, 80 executadas, 60 medidas). Não usar planilhas reais como dados de desenvolvimento.
