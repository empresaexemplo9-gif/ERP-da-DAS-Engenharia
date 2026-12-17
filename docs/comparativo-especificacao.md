# Comparativo: especificação funcional × sistema EAR

Situação do sistema frente ao documento "Especificação funcional e roteiro de demonstração" (1.084 linhas, 12 módulos, 29 anexos),
depois da segunda auditoria, feita frase a frase. O histórico do que entrou em cada lote está em `revisao-especificacao.md`.

Legenda: ✅ atendido · ◐ atendido em parte (o texto diz o que falta) · ☐ em aberto · ⏳ depende de definição do cliente

**Posição em 17/12/2026, depois da terceira auditoria (lotes 23 e 24, migrações 0097 a 0099 em produção).**

| Situação | Linhas deste comparativo |
|---|---|
| ✅ Atendido | 76 |
| ◐ Atendido em parte | 6 |
| ☐ Em aberto | 0 |
| ⏳ Depende de definição da DAS | 12 (cerca de 25 definições) |

**Resumo.** A segunda auditoria apontou cerca de 150 pontos em aberto além dos que dependem do cliente. Foram resolvidos cerca de 140 em 22 lotes.
Uma terceira auditoria, com cinco leitores independentes cobrindo as 1.084 linhas e os anexos, apontou mais 45 lacunas (nenhuma estava nesta lista). Foram fechadas 41; as 4 restantes estão abaixo como atendidas em parte.
Não há ponto em aberto sem dependência do cliente; 2 estão atendidos em parte (fotos na página do dono, à espera de um teste com foto real, e senha forte/2FA, checadas só na tela), e cerca de 25 definições dependem da DAS.

**Como foi conferido.** Cada lote tem teste de aceite no banco (69 roteiros em `tests/`), e as funções em produção foram comparadas com as testadas.
As telas foram abertas num navegador local com a obra fictícia DEMO-001; a função das fotos do checklist foi chamada já publicada; o site publicado não foi aberto nesta revisão, e parte das telas só foi conferida por compilação
(os casos estão indicados em cada lote de `revisao-especificacao.md`).

## 1. Perfis, alçadas e cadastros (spec 1–173)

- ✅ Empresa, obras, depósitos, frentes, contrato com revisões, serviços, 48 centros de custo, insumos, equipamentos, funções, colaboradores, fornecedores e índices.
- ✅ Alçadas de compra, planejamento, ponto, DGP, fechamento e reabertura.
- ✅ Aluguel interno do equipamento próprio só pelo diretor; revisão de contrato aprovada e preço de item já medido congelados.
- ✅ ADM de equipamentos anexa nota e escolhe operador sem ver dados pessoais; DP programa o pagamento da folha e das guias.
- ✅ Custo de terceiro lançado à mão e aluguel de alojamento passam por engenheiro e diretor.
- ✅ Pedido de carga de diesel registrado, com aviso de tanque abaixo do mínimo.
- ✅ Importação por planilha de serviços, centros de custo, insumos, fornecedores, funções e frota.
- ✅ ADM consulta os custos da sua obra por serviço e centro de custo (sem a folha), cadastra alojamentos e escolhe o alojamento do colaborador.
- ✅ Carga inicial de colaboradores por planilha (entram ativos; só DP ou diretor).
- ⏳ Numeração definitiva e grupo de cada centro de custo (inclusive avarias e desgaste); o que o controller enxerga de pessoal; se o diretor pode aprovar os dois níveis sozinho; ligação do usuário ao cadastro de funcionário; 2FA obrigatória.

## 2. Planejamento (spec 174–215)

- ✅ Plano de ataque, recursos por dia, por unidade e por mês, distribuição mensal com custo e faturamento acumulados, resumo por serviço e centro de custo.
- ✅ Duplicar o plano e criar o plano do saldo sem perder campos (lubrificante, leis sociais, mês de início, parâmetros, físico mensal, vínculos, setor e dados de equipamento).
- ✅ Parâmetros técnicos do plano, usados como padrão nas fichas do apontador.
- ✅ Quantidade total por recurso; geradores de diesel e lubrificante, salário com horas extras e leis sociais, locação com garantia, frete e mobilização.
- ✅ Linha de equipamento com forma de locação, garantia e consumo; quadro de horas e litros previstos.
- ✅ Quadro de pessoal por função e mês com horas extras previstas; indireto por setor e por centro de custo.
- ✅ Faturamento pelo saldo a medir ou pela quantidade planejada; resultado por item do contrato; rentabilidade por serviço na comparação de versões.
- ✅ Setor também no cadastro das equipes.
- ⏳ Negociações de preço; "imposto do planejado"; cubação por estaca e cronograma diário (a especificação os trata como desejáveis).

## 3. Produção e fichas do apontador (spec 216–282, anexos 2–8 e 21–23)

- ✅ Produção diária por serviço, frente e trecho; fichas do apontador com cálculo e conferência; folha em branco para o campo.
- ✅ Materiais das fichas baixam o estoque e entram no consumo plano × campo; vários materiais por ficha.
- ✅ Produção do ano × físico planejado por serviço e mês, com dias trabalhados, média por dia, avanço acumulado e justificativa do desvio.
- ✅ Executado e não medido: relatório com valor e mês previsto; na projeção entra só como faturamento.
- ✅ Veículos de terceiros, carreteiro por viagem, diária, hora ou momento de transporte; relatórios por destino e por equipamento de carga; medição do transportador sugerida pelas viagens e pela produção.
- ✅ Ficha de microrrevestimento; taxa em kg/m² na aplicação de CBUQ; produtividade da equipe por dia e motivo de não produzir.
- ✅ Fichas no detalhe do papel: faixa por ticket na usina, estaca de origem por viagem na terraplenagem e horários das viagens na ficha de BGS.
- ✅ Quantidade calculada pelo trecho na produção diária, por estacas ou por quilômetros.
- ✅ Taxa do contrato ao lado da taxa do plano e da de campo; distância média real de transporte × distância licitada.
- ⏳ Liberação de frente pela topografia como condição para produzir: a especificação não diz o que bloquear.
- ⏳ Fórmula do indicador produção × hora extra; layout final das fichas dos anexos 21 a 23.

## 4. Equipamentos, checklists e diesel (spec 283–360, anexos 6, 11 e 24–29)

- ✅ Frota, alocação por obra e serviço, apontamento com medidor, checklists de entrada, saída e diário, validação do dono por link.
- ✅ Todo equipamento presente gera custo: garantia mínima ou mensal proporcional aos dias, também para o próprio.
- ✅ Saída da obra exige checklist de saída; a leitura dele limita o medidor apontado; leitura final no checklist.
- ✅ Custos por equipamento, serviço e mês (horas, paradas com motivo, diesel, lubrificante, manutenção); lubrificante valorizado.
- ✅ Comparativo por serviço com medido, efeito do preço e efeito das horas; consumo real × padrão × planejado.
- ✅ Medição de locação com valor unitário, tanque na entrada e na saída e aviso de acerto de diesel.
- ✅ Ocorrências com data e hora reais e total de peças compradas; peça da compra ligada à ocorrência com serviço sugerido.
- ✅ Cartão combustível com importação, lançamento manual e lançamento no apontamento; diesel comprado direto no consumo do equipamento.
- ✅ Acerto de diesel com o locador: com a capacidade do tanque no cadastro, a medição de locação mostra os litros de diferença entre entrada e saída e o valor pelo preço médio das compras de diesel dos últimos 90 dias. O desconto continua sendo lançado pelo usuário na medição.
- ◐ Fotos na página de validação do dono: botão na página pública e função no servidor que entrega links temporários a quem tem o link do checklist. Publicado, mas ainda não exercitado de ponta a ponta com um checklist real com fotos.
- ⏳ Regra do desconto por parada mecânica "conforme o contrato"; e-mail automático ao dono.

## 5. Compras e estoque (spec 361–405)

- ✅ Compra com dois níveis de aprovação, parcelas, anexo obrigatório, mês de custo, importação de XML, reclassificação e cancelamento com motivo.
- ✅ Estoque por depósito com saldo, transferências, inventário e justificativa; insumo de estoque só segue com destino físico.
- ✅ Custo posto obra com frete marcado no item.
- ✅ Rotas de frete (fornecedor → depósito, distância, DT fixa, preço por km) e frete esperado ao lado do frete lançado.
- ⏳ Custo da compra antes do envio para aprovação; nota que chega depois do fechamento (hoje entra pelo mês de custo em aberto).

## 6. Pessoal, ponto, alimentação e folha (spec 406–576, anexos 9, 15–20 e 23)

- ✅ Admissão com checklist e fluxo obra → DP, desligamento com recibo do eSocial, transferência com equipe de destino.
- ✅ Custo da folha dividido entre as obras pelos dias de ponto de quem foi transferido.
- ✅ Ponto diário com tipos de dia, horas extras, noturno, banco de horas, equipe do dia gravada e folha em branco no formato pedido.
- ✅ Limites de horas extras por dia útil, sábado, domingo e feriado e folga trabalhada; horas acima do limite como hora extra, banco, premiação ou gratificação.
- ✅ Painel e relatório de horas acima do limite por colaborador, por equipe e por mês, ao lado da produção.
- ✅ Alimentação: mapa de conferência, pedido do dia, lista nominal para assinatura, marmitas por equipe, taxas autorizadas e vínculo da nota.
- ✅ Folha com insalubridade, periculosidade, DSR, noturno, guias, 13º com média de variáveis, férias, rescisão, remessa e retorno bancário.
- ✅ DGP na próxima folha com custo no mês do erro, hora extra com DSR e baixa automática; justificativa do ajuste pós-fechamento.
- ✅ Quadro de funções previsto × pago, comparativo por colaborador, horas extras previstas × realizadas e estimativa de pessoal antes da folha.
- ✅ Lista nominal de alimentação: o escritório (indiretos) sai numa lista própria, antes das listas por equipe.
- ✅ Transferência: o custo é dividido, a obra de origem continua listando o colaborador no ponto até a véspera da transferência, e cada dia só pode ser lançado na obra em que ele estava.
- ✅ Percentual da hora extra configurável por tipo de dia e horário padrão por dia da semana.
- ✅ Configuração do ponto com vigência: a mudança vale a partir de uma data (ou dos períodos ainda abertos) e os dias anteriores seguem a regra antiga. O dia de início do período não tem vigência.
- ⏳ Banco de horas por dia da semana: depende do esclarecimento do banco de 3,5 h.
- ✅ Incidências das rubricas (INSS, IRRF, FGTS, DSR, 13º e férias) usadas no cálculo da folha e da média de variáveis.
- ✅ Nota de alimentação dividida entre os serviços pelas refeições do período, enquanto a compra não seguiu para aprovação.
- ✅ DP marca a documentação da admissão como conferida (em registro), com aviso à obra.
- ⏳ Quem marca "não se aplica" no checklist admissional; regra noturna da vigilância; tipos de dia permitidos; banco de 3,5 h no sábado; elegibilidade e teto de alimentação.

## 7. Medições e terceiros (spec 577–599)

- ✅ Medição do cliente com prévia, aprovação, NF e valor da nota; saldo por item; reajuste por índice.
- ✅ Contratos e medições de subempreiteiros com aprovação, retenções e conta a pagar; quantidade sugerida pela produção e pelas viagens.

## 8. Fechamento mensal (spec 600–650, anexos 10 e 14)

- ✅ RD do mês por serviço e centro de custo com Projetado I e II, justificativas, fechamento e reabertura; RD por grupo de custo.
- ✅ RD do ano: acumulado e 12 meses na árvore serviço → grupo → centro de custo; consolidado de várias obras com filtros.
- ✅ Detalhe com fornecedor e anexo; lista do mês das medições de equipamentos e de terceiros.
- ✅ Alíquotas de imposto não alcançam mês fechado; diretor grava em mês fechado com justificativa, sem reabrir.
- ✅ Abertura até o lançamento de origem: no RD do mês, no RD por grupo, no quadro anual, no RD do ano (por centro de custo), no resultado da obra e nos lançamentos e razão contábeis (documento de origem).
- ⏳ Decomposição em Δ quantidade e Δ indefinido; se "projetado" é o plano ou a projeção; validação de Projetado I e II com um exemplo real.

## 9. Projeção anual (spec 651–680, anexos 12 e 13)

- ✅ Projeção por versões, meses realizados e projetados, saldo por item com distribuição, custo por centro de custo.
- ✅ Cópia editável do planejamento (produção por dia com a média real, preços, recursos, serviços), custo do saldo por ela e registro do que mudou em relação ao plano.
- ✅ Percentual de custo separado do de faturamento; indireto residual até dezembro; executado e não medido sem custo em dobro.
- ✅ Registro do que mudou em relação à projeção anterior, com observação; ganhos e perdas com valor; anexos; quadro com acumulados e comparação com o plano.
- ✅ Comparação entre duas versões salvas da projeção: itens do saldo, lucratividade e, serviço a serviço e recurso a recurso, o que foi incluído, retirado ou alterado.
- ⏳ Regra da simulação de reequilíbrio.

## 10. Impostos, financeiro e contábil (spec 681–745)

- ✅ Impostos por município e regime, retenções, guias; contas a pagar e a receber, programação, baixa total e parcial, comprovante, conciliação, fluxo de caixa com projetado.
- ✅ Contabilidade: plano de contas, lançamentos, balancete, razão, de-para, depreciação, apoio e retenções por NF.
- ✅ Título avulso cancelado com motivo; prazo médio de recebimento por cliente e obra.
- ✅ Financeiro só lança título avulso de guia, reposição de caixa ou adiantamento; outra natureza, só o diretor.
- ⏳ Média do ISS de 3 meses ou 4%; alíquota por tipo de cliente; layout de exportação do contador; validação do plano de contas; mais de um CNPJ.

## 11. Regras gerais e requisitos não funcionais (spec 746–790)

- ✅ Auditoria de criação, alteração e exclusão; exclusão com motivo em nove tabelas; perfis e acesso por obra em todas as tabelas.
- ✅ Só dados fictícios no ambiente de demonstração (obra DEMO-001).
- ✅ Exclusão com motivo: compras, lançamentos de custo e títulos são cancelados; nos demais documentos e cadastros (31 tabelas) a exclusão exige motivo e guarda o registro inteiro na auditoria. Linhas de rascunho (recursos do plano, itens de ficha, parâmetros) excluem direto, com registro na auditoria.
- ◐ Senha forte e verificação em duas etapas: checadas só na tela; a verificação é opcional.
- ✅ Parâmetros com vigência (leis sociais, lubrificante, densidade do CBUQ), sem alcançar mês fechado; sem cadastro, vale o planejamento do ano.
- ✅ Arredondamento na gravação: moeda com 2 casas, quantidades e preços unitários com até 4 (vale para o que for gravado daqui em diante).
- ⏳ E-mail automático; backup e política de senha do serviço de banco; aplicativo offline (fase posterior).

## Terceira auditoria: o que ficou em parte

- ◐ Lista diária de alimentação por fornecedor: a lista sai por equipe (escritório à parte), com uma assinatura por refeição; não há uma lista separada para cada fornecedor.
- ◐ Transporte de massa em t·km: entra no resumo de carreteiros e na medição sugerida; o relatório detalhado de viagens ainda traz só as fichas de viagem.
- ◐ DGP avulso de hora extra: usa o percentual de hora extra da obra, mas a base não inclui insalubridade ou periculosidade nem DSR (a forma "na próxima folha" calcula como a folha). O serviço do custo é o do cadastro atual do colaborador.
- ◐ Marmitas: há o mapa do mês por fornecedor, mas a diferença para o ponto não entra na trava da nota (a nota é conferida pelo valor do ponto).

## Limites conhecidos, já informados

Arquivos do eSocial são rascunhos; a remessa bancária precisa de homologação do banco; as guias são estimativas;
as tabelas de folha, as rubricas e o plano de contas estão marcados como exemplo até a conferência do DP e do contador.
