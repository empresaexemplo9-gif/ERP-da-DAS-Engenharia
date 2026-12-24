# EAR · gestão de obras da DAS Engenharia

Sistema de gestão de obras rodoviárias. Cada fato é lançado uma única vez e alimenta o resto:
obra + mês de competência + serviço + centro de custo.

## O que esta versão faz

| Módulo | Tela | Entregue |
|---|---|---|
| M0 Cadastros | Cadastros, Usuários e acessos | Obras, 16 serviços, 48 centros de custo (CC0001–CC0048) com grupo, insumos, fornecedores, funções, frota, perfis por obra |
| Contrato | Contrato e RPFO | Itens com preço inicial, revisões versionadas, quantidade vigente = última revisão aprovada pelo cliente |
| M1 Planejamento | Planejamento | Versões, plano de ataque, recursos por dia / unidade / mês com CC, distribuição mensal, resumo por CC, comparação de versões, aprovação do diretor e congelamento |
| M2 Produção | Produção diária, Fichas do apontador | Lançamento por item, frente e estaca; cálculo por dimensões; mês previsto de medição; doze fichas do apontador com tela de digitação na ordem do papel, cálculo de cada uma (volume, momento de transporte, toneladas, espessura, taxa), lançamento na produção ao conferir e impressão da ficha em branco |
| M3 Equipamentos | Equipamentos e diesel | Apontamento de horas e diesel, consumo real × padrão, medição mensal (próprio e alugado) gerando custo; checklist de entrada, saída e diário por modelo de equipamento, com fotos, ocorrência automática para item NÃO OK, bloqueio de apontamento sem entrada e validação do dono por link; ocorrências mecânicas |
| M4 Compras | Compras e NF | NF com anexo obrigatório, itens por serviço e CC, parcelas, aprovação engenheiro → diretor, programação e pagamento |
| M5 Pessoal | Colaboradores, Ponto diário, Folha, DGP | Admissão com checklist de 14 documentos e finalização pelo DP; ponto diário por equipe com tipos de dia, horas extras 50%/100% e separação do que passa do limite; mapa do mês; aprovação do engenheiro; folha (salário, HE, DSR, INSS, IRRF, FGTS, encargos) com holerite; custo de pessoal por serviço e CC; DGP com custo no mês do erro; férias com 1/3 e abono, 13º em duas parcelas e rescisão (aviso, proporcionais, multa do FGTS) |
| Materiais | Materiais e estoque | Estoque físico só de quantidades: entrada pela compra com depósito de destino e conversão de unidade, saída pelo material aplicado na produção, requisição avulsa, transferência entre depósitos, inventário com justificativa e relatório comprado × aplicado |
| M6 Medições | Medição do cliente | Prévia e medição aprovada com NF; executado × medido × aguardando medição × a executar; reajustamento por índice (tabela mensal por grupo, data-base por obra), com valor a preço inicial e reajuste separados |
| M10 Financeiro | Financeiro | Contas a pagar e a receber geradas pelas outras telas, programação e baixa de pagamentos, estorno com motivo, retenções da NF, fluxo de caixa diário/semanal/mensal, contas bancárias, conciliação por extrato OFX e caixa da obra |
| M11 Contábil | Contábil | Plano de contas e de-para configuráveis, lançamentos de partida dobrada gerados dos eventos (compra, pagamento, NF, recebimento, folha, caixa), balancete e razão por obra e consolidado, exportação CSV e conciliação gerencial × contábil |
| M9 Impostos | Impostos | ISSQN por município com dedução de materiais e participação no faturamento, tributos federais por tipo de obra, retenções sugeridas por cliente, tudo com vigência; apuração do mês e geração das guias em contas a pagar; RD, projeção e contábil usam a alíquota do módulo |
| M7 Fechamento | Fechamento mensal (RD) | Realizado × Projetado I × Projetado II por serviço → grupo → CC, lançamentos de origem, justificativas, fechamento e reabertura; análise de preço planejado × praticado por recurso (Projetado I) e os 12 meses do ano lado a lado |
| M8 Projeção | Projeção anual | Meses fechados vêm do realizado; versões salvas são imutáveis; diferença para a anterior |
| Transversal | Auditoria | Quem, quando, valor anterior e novo, motivo |

## Regras garantidas no banco (não só na tela)

- Planejamento aprovado não pode ser alterado nem excluído, por nenhum perfil.
- Mês fechado não aceita lançamento nem alteração; só o diretor, com justificativa registrada.
- Situação de compra, planejamento, medição e projeção só muda pelo fluxo de aprovação.
- Exclusão de compra é lógica (cancelamento com motivo).
- Cada usuário só vê as obras liberadas e o que o perfil usa (RLS). Conta nova fica pendente até o diretor liberar.

## Ainda não faz (próximas fases)

A lista completa do que a especificação pede e ainda está pendente ou parcial, seção por seção, está em
[`docs/comparativo-especificacao.md`](docs/comparativo-especificacao.md).
O que entrou em cada lote da segunda auditoria, e como foi conferido, está em [`docs/revisao-especificacao.md`](docs/revisao-especificacao.md).

Roteiro para apresentar o sistema ao cliente: [docs/roteiro-demonstracao.md](docs/roteiro-demonstracao.md). Ele usa a obra fictícia e as contas de demonstração, que saíram da produção no início do uso real; hoje serve como registro.


Integrações que já existem: leitura do **XML da NF-e** na compra (fornecedor pelo CNPJ, número, data, itens com frete, IPI,
ST e desconto, e duplicatas como parcelas; o XML fica anexado), importação do **extrato do cartão combustível** em CSV
(conferência de litros por equipamento contra o diesel apontado, sem duplicar ao reimportar) e botão **Excel** no topo de
todas as telas, que baixa em `.xlsx` as tabelas que estão sendo vistas.

Ainda não há: XML de NFS-e (varia por prefeitura), extrato do cartão em formato que não seja CSV, consulta da nota na
SEFAZ e transmissão ao eSocial (depende de certificado digital).

A folha calcula o adicional noturno (janela, percentual, hora reduzida e prorrogação depois do fim da janela configuráveis por obra) e, ao ser fechada, gera
as guias de INSS, FGTS e IRRF em contas a pagar (valores para programação; a guia oficial é a da DCTFWeb e do FGTS
Digital). Paga também os adicionais de insalubridade (10, 20 ou 40% do salário mínimo, ou do salário se a convenção
mandar) e de periculosidade (30% do salário), definidos por colaborador, que integram horas extras, adicional noturno,
férias, 13º e rescisão. Falta sem justificativa desconta o dia e o descanso remunerado da semana (domingo e feriado),
com opção por obra de não descontar. A tela "Alimentação" confere as refeições marcadas no ponto com a nota de cada fornecedor.
O financeiro gera o **arquivo de pagamento ao banco** (remessa CNAB 240, padrão FEBRABAN) com os pagamentos programados para uma data,
por PIX (favorecido com chave cadastrada), crédito em conta ou TED: fornecedores, férias, 13º, rescisão e DGP; a folha, por colaborador, só quando o diretor gera.
Guias e boletos não entram e cada banco precisa homologar o arquivo. O **retorno do banco** é lido na mesma tela: o que o
banco confirmou como pago é baixado; rejeitados (com o motivo) e agendados continuam programados.
Na folha ainda não há: eventos do eSocial.
As tabelas de INSS e IRRF vêm com valores de **exemplo (referência de 2024)**: a folha calcula para conferência, mas só
fecha depois que o DP cadastra as tabelas do ano e desmarca "exemplo".

Títulos a pagar e a receber aceitam **baixa parcial**: cada parte paga vira uma linha própria e o título segue em aberto pelo saldo. O fluxo de caixa inclui o **faturamento projetado**
dos meses sem medição e o **custo projetado** ainda não lançado (última projeção salva ou planejamento aprovado), em colunas próprias e com opção de não contar no saldo.

No contábil: o plano de contas, o de-para e as contas dos lançamentos automáticos vêm como **exemplo** e precisam ser
validados pelo contador; a exportação é um CSV genérico (o leiaute do software do contador não está definido); não há
depreciação, encerramento de exercício nem obrigações acessórias (SPED, ECD, ECF, EFD), que continuam com a contabilidade.

Simplificações que precisam de validação do diretor:

- **Projetado I**: a coluna mostra o custo de 30 dias do planejamento, e a análise de preço por recurso depende de vincular cada recurso do plano ao insumo, equipamento ou função.
- **Justificativa** é exigida quando o desvio passa do limite em R$ **e** em % (padrão R$ 1.000 e 5%, editável por obra).
- **Grupo (GCC) de cada CC** é uma sugestão inicial.
- **Projeção**: os meses futuros são digitados pelo engenheiro (pré-preenchidos pelo planejamento ou pela projeção anterior).

## Estrutura

- `supabase/migrations/` – esquema, regras, permissões e carga inicial (Postgres / Supabase).
- `tests/aceite.sql`, `tests/aceite_pessoal.sql`, `tests/aceite_eventos.sql`, `tests/aceite_financeiro.sql`, `tests/aceite_contabil.sql`, `tests/aceite_impostos.sql`, `tests/aceite_checklist.sql`, `tests/aceite_estoque.sql`, `tests/aceite_reajuste.sql`, `tests/aceite_fichas.sql`, `tests/aceite_rd_precos.sql`, `tests/aceite_noturno_guias.sql`, `tests/aceite_cartao.sql`, `tests/aceite_adicionais.sql`, `tests/aceite_dsr.sql`, `tests/aceite_prorrogacao.sql`, `tests/aceite_guia_eventos.sql`, `tests/aceite_remessa.sql`, `tests/aceite_parcial.sql`, `tests/aceite_fat_projetado.sql` e `tests/aceite_custo_projetado.sql` – testes de aceite reproduzíveis sobre a obra fictícia `DEMO-001`.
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

A produção está em uso real desde 24/12/2026: começa vazia e é alimentada pelos usuários da empresa, cada um no seu setor, ou pela presidência e diretoria, com acesso total. Veja [docs/implantacao-uso-real.md](docs/implantacao-uso-real.md).

A obra `DEMO-001` (contrato de 100 un, 80 executadas, 60 medidas) é fictícia e existe só no banco criado pelas migrações, para os testes automáticos. Não usar planilhas reais como dados de desenvolvimento.
- [Guia de primeiro uso](docs/guia-primeiro-uso.md): o que decidir e cadastrar antes de usar com dados reais.
