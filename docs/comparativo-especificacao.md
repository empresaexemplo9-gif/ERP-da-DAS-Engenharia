# Comparativo: especificação funcional × sistema EAR

Comparação seção por seção do documento "Especificação funcional e roteiro de demonstração" com o que está implantado.
Só aparece aqui o que estava **ausente ou parcial** na auditoria; o que não está listado foi conferido como atendido.

Legenda: ✅ implantado · ◐ implantado em parte (o texto diz o que falta) · ☐ pendente

As referências (A1, B2…) agrupam os requisitos por seção do documento; "spec" indica as linhas do texto original.


## A. Cadastros e perfis (spec 1-173)

- ✅ A1 empresa (razao, cnpj, regime padrão) + aba
- ✅ A2 obras.engenheiro responsável; A3 obras.processo; A28 regime como select
- ✅ A4 contrato_itens dt_licitada, taxa_licitada; A5 grupo de reajuste aceita grupos de `indices`
- ✅ A6 insumos.grupo_reajuste; A7 histórico de preços por insumo/obra (view + tela)
- ✅ A8 fornecedor carreteiro: cubagem_m3, preco_km, unidade (t·km / m³·km)
- ◐ A9 (falta A13 lista real, A14 cálculo km/L) equip operador_id; A10 equip_alocacoes (histórico obra/serviço); A11 locacao_ini/fim; A12 locador_id->fornecedores; A13 emails vários; A14 km/L p/ odômetro; A15 modelo texto; A16 obra atual = qualquer obra
- ✅ A17 equipes.servico + frente da produção escolhida das equipes
- ✅ A18 aba GCC (diretor) e opções do CC vindas da tabela
- ◐ A19 (A20 RD p/ ADM não feito) ADM lança caixa da obra; A20 ADM consulta RD (leitura); A22 adm_equip lança compra de peças; A24 controller lê projeção
- ✅ A25 imprimir checklist diário em branco
- ◐ (feitos: alojamento como contrato de imóvel A21, chamado de mecânico com aviso e urgência A23; pedido de carga de diesel segue pelo aviso de tanque no mínimo; A27 aguarda definição) A21 alojamento (definir: compra no CC0016); A23 chamada de mecânico / pedido de carga de diesel (ver seção 6); A27 "negociações" (indefinido)

## B. Planejamento e produção (spec 174-282)

- ◐ (feitos: relatório no painel com mês previsto e entrada no fluxo de caixa; entrada na projeção NÃO) B1 executado e não medido: relatório (qtd, valor, mês previsto) e entrada na projeção/fluxo no mês informado
- ◐ (feitos: custo unitário e resultado por serviço, % indireto/direto, custo unitário × preço por item do contrato; abrir por tipo de recurso NÃO) B2 tela custo unitário × preço por item (abre por tipo de recurso) + B3 % indireto = indireto/direto + B16 rentabilidade por serviço/item
- ✅ B4 faturamento do plano com reajuste e arredondamentos, qtd do plano
- ✅ B5 plano do ano seguinte a partir do saldo (plan_do_saldo)
- ✅ B6 plan_dist.dias_trab/qtd física; B7 plan_servicos.mes_inicio, ordem + distribuição automática
- ◐ (feito por geradores de linhas com a regra: diesel + lubrificante %, salário + HE com DSR + leis sociais %, locação com garantia) B8 diesel e lubrificante (5% parametrizável) no plano; B9 garantia de horas na locação do plano; B10 HE + DSR + leis sociais % no plano
- ✅ (feitos: parâmetros do plano e abas por tipo de recurso com rótulos e padrões próprios de cada tipo) B11 abas por tipo de recurso com campos próprios; B12 parâmetros técnicos (jsonb) no plano
- ◐ (feitos: resumo nas linhas de CC, comparação por serviço, resultado e acumulado mensal) B13 resumo de custos nas 48 linhas de CC c/ subtotais; B14 comparação de versões por serviço; B15 distribuição mensal com resultado e acumulado
- ◐ (feitos: consumo de materiais, eficiência e produção por dia e frente × meta) B17 consumo de materiais taxa projeto × campo; B18 eficiência (prod real/dia ÷ planejada); B19 produção por dia e frente × meta
- ✅ B20 resumo de carreteiros p/ pagamento (viagens); B21 momento de transporte como produção
- ✅ B22 avanço físico por trecho/estaca; B23 produção × HE por equipe
- ◐ (feitos: usina com CAP, óleo, rejeito e teor; escavadeira e m³/h; reparo profundo; TSD com diferença para o projeto; reciclagem; destino/cascalheira como campo) B24 CBUQ usina: CAP, óleo, agregados, rejeito, teor, L/t; B25 terraplenagem: escavadeira, destino, m³/h; B26 ficha reparo profundo/remendos; B27 cascalheira; B28 TSD diferença p/ projeto; B29 reciclagem cimento/m³, brita/m²
- ◐ (feitos: Diário EH → equipamentos, km, comprimento, assinaturas na viagem, acumulado na usina; topografia liberando frente, status medido e tolerância cadastrada NÃO) B30 Diário EH grava em equip_apontamentos; B31 topografia libera frente; B32 km_ini/km_fim; B33 status medido/não medido; B34 comprimento; B35-37 colunas das fichas (assinaturas, acumulado); B38 tolerância cadastrada
- ✅ desejável: anexo de cubação no planejamento

## C. Equipamentos e compras (spec 283-405)

- ✅ C1 (feitos: medição de locação como documento com período, descontos, valor final, fatura anexada e aprovação antes da conta a pagar, dia de corte da medição por obra) medição de equipamento alugado vira documento de cobrança (compra 'Fatura de locação') com aprovação e conta a pagar; C3 equip_medicoes como documento (período, descontos por parada, valor final, status), dia de corte por obra
- ✅ C2 (contrato, anexo obrigatório e aprovação engenheiro → diretor) medição de terceiro vira compra com anexo/aprovação (ver D1)
- ◐ (feitos: tanque como estoque com baixa pelo apontamento, origem do abastecimento, medidor, mínimo com aviso; inclusão manual no cartão NÃO) C4 tanque de diesel como estoque (saída = litros apontados; régua = inventário); C5 abastecimentos (origem tanque/comboio/cartão, medidor); C20 mínimo do tanque + sugestão de pedido de carga; C21 cartão: inclusão manual e serviço
- ✅ C6 custo de diesel/lubrificante por equipamento (litros × preço médio) exibido; C7 compra_itens.equipamento_id/ocorrencia_id e custo de manutenção por equipamento; C32 destino físico "equipamento"
- ◐ (feitos: avisos no sino para compra, checklist contestado e admissão; e-mail automático ao dono NÃO, continua por link) C8 notificações (tabela + contador no menu) em compra_transicao; C10 checklist contestado avisa; C9 e-mail automático ao dono (Edge Function) — hoje mailto
- ☐ C11 negociações de preço com aprovação eng→diretor
- ✅ C12 apontamento: frente; C13 operador_id; C14 horas à disposição; C15 alerta leitura menor/salto, km separado
- ✅ (feitos: locação mensal proporcional aos dias na obra C16 e checklists de entrada e saída com a validação do dono na medição C18, leitura do checklist de entrada como limite do apontamento C17) C16 locação mensal proporcional aos dias na obra (checklists); C17 medidores dos checklists como limites; C18 medição mostra checklists entrada/saída e validação
- ◐ (feitos: km/L e % de desvio por obra; comparação com o planejado NÃO) C19 consumo km/L, × planejado, % desvio configurável por obra
- ◐ (feitos: mecânico próprio/terceiro, pendências NÃO OK mostradas no checklist, foto do tanque, histórico por equipamento, diferenças entrada × saída como ocorrência, duas assinaturas obrigatórias na entrada e na saída; e-mail à sede para equipamento próprio NÃO) C22 ocorrência: mecânico próprio/terceiro, parada_em editável; C23 item NÃO OK pendente aparece nos diários; C24 diferenças entrada×saída viram ocorrência; C25 foto do tanque obrigatória; C26 assinatura obrigatória + do operador; C27 e-mail sede p/ próprio
- ◐ (feitos: horas por serviço, disponibilidade, paradas por motivo e histórico de manutenção por equipamento, custo de equipamento por serviço planejado × ajustado × realizado C29) C28 relatório de horas por serviço + disponibilidade + motivo de parada; C29 custo de equipamento por serviço planejado×realizado×medido; C30 histórico de manutenção/NÃO OK por equipamento
- ◐ (feitos: dividir item entre serviços, saldo de estoque numa data, cadastro rápido de fornecedor, série obrigatória, atalho de aprovações, caixa da obra com comprovante e reposição; mês de custo da compra diferente do mês de emissão, com justificativa C37, justificativa de comprado × aplicado por material e mês C36, custo do material posto na obra com frete C34; custo ao lançar com ponto em aberto C39 NÃO) C31 rateio de item da compra entre serviços por %; C33 caixa da obra com comprovante e reposição vinculada; C34 custo do material posto na obra (frete, DT fixo); C35 saldo de estoque numa data; C36 justificativa comprado×aplicado por material; C37 reclassificar compra para outro mês; C38 "+ fornecedor" no form; C39 custo ao lançar (ponto em aberto); C40 série obrigatória NF-e/NFS-e; C41 atalho "Minhas aprovações"

## D. Pessoal e medições (spec 406-599)

- ✅ D1 (tela Contratos de terceiros) contratos e medição de subempreiteiros/carreteiros (itens, vigência, retenções, aprovação, conta a pagar, saldo)
- ✅ D2 conta a pagar ao locador (= C1)
- ◐ (feitos: rascunhos de remuneração S-1200, admissão S-2200 e desligamento S-2299 para conferência, com os dados cadastrais necessários; nada é transmitido daqui, o envio é do sistema de folha homologado) D3 eSocial (S-2200/S-1200/S-2299) — só geração de arquivo é possível
- ✅ (feitos: painel de horas acima do limite D5, mão de obra prevista × paga por serviço e tipo D6, rubricas da folha com código, natureza e incidências e folha por rubrica em Excel D4, horas acima do limite pagas ou levadas ao banco de horas por obra e período, com saldo acumulado por colaborador) D4 rubricas da folha + classificação das horas acima do limite por obra/período; D5 painel de alertas de horas acima do limite (semana/mês/reincidência); D6 relatórios de pessoal (quadro indireto previsto×pago, por colaborador, produção×HE, HE realizada×prevista)
- ✅ (feitos: documento obrigatório com upload D7, pagamento avulso ou na próxima folha D8, encargos no custo D9, DGP destacado no RD e no detalhe do mês fechado com o motivo D10) D7 DGP anexo obrigatório + upload; D8 DGP avulso ou próxima folha; D9 DGP com encargos e rateio; D10 DGP em mês fechado no drill-down + justificativa
- ◐ (feitos: trava da nota acima do apurado com tolerância e justificativa D11, rateio do período por serviço para dividir a nota D12, pedido do dia por fornecedor e equipe D13/D16, exceção de um dia D14, modalidade e sigla D15; o rateio é mostrado, não lançado sozinho na compra) D11 alimentação bloqueia aprovação da compra acima do limite; D12 rateio da NF de alimentação por serviço; D13 marmitas por equipe; D14 exceção de fornecedor de um dia; D15 modalidade marmitex/mesa + sigla; D16 lista diária impressa por fornecedor
- ✅ (matriz tipo de dia × dia = Mapa do mês) D17 folha de ponto impressa própria (cabeçalho, manhã/tarde, assinatura, produtividade); D18 entrada2/saida2; D19 horário de produtividade da equipe; D20 carga por dia da semana (ponto_config_dia); D21 limite HE sábado e DT separados; D22 vigilância regra própria; D23 matriz tipo de dia × dia
- ✅ ("em registro" = situação Em registro no DP) D24 transferência entre obras com data (lotações); D25 demissão pedida pela obra; D26 situação "em registro"; D27 aviso à obra (notificação)
- ◐ (feitos: desconto com detalhe, adiantamento salarial com título a pagar e desconto na folha, alojamento com aluguel mensal D30; estimativa de encargos D29 NÃO) D28 descontos vale/pensão/adiantamento + adiantamento salarial; D29 estimativa de encargos enquanto não há folha; D30 alojamento: contratos de imóveis → custo CC0016
- ◐ (feitos: resumo por equipe e função com 100% dentro do limite D31, destaque da linha D32, subtipo de reembolso, gratificação e desconto D33/D34; passagens como relatório próprio NÃO) D31 resumo do ponto por equipe, função, HE100 dentro do limite, passagens; D32 destaque da linha acima do limite na digitação; D33 reembolso passagem × alimentação separados; D34 ajuste de HE e subtipo de gratificação
- ◐ (feitos: material aplicado, RPFO e saldo na medição, selo de atraso, resumo medido/faturado/recebido e prazo médio D38; D37 NÃO) D35 medicao_nf.material_aplicado; D36 medição mostra Qtd RPFO e saldo; D37 mês previsto dos não medidos; D38 resumo executivo medido/faturado/recebido/prazo médio; D39 selo de prévia atrasada (dia 15)
- ◐ (feitos: empresa D43, CNH obrigatória por função D40, CPF obrigatório e CTPS D42; D41 a confirmar) D40 CNH obrigatória p/ motorista/operador (flag em funções); D41 "não se aplica" só DP (confirmar); D42 CPF obrigatório no envio + CTPS nº/série; D43 campo empresa do colaborador

## E. RD, projeção, impostos, financeiro, contábil, transversais (600-790)

- ✅ E1 contas a pagar recebe medição de equipamento alugado e de terceiros (= C1/D1)
- ✅ (feitos: saldo a medir por item com preço reajustado e deságio E2, distribuição por mês com soma até 100% e recálculo do faturamento E3, mudança em relação à projeção anterior E4, custo dos meses em aberto pelos recursos do plano com indireto mensal) E2 projeção montada pelo saldo (RPFO − medido), serviços/recursos clonados do plano, preços com histórico, executado não medido como faturamento; E3 distribuição do saldo por item (% custo/fat por mês, soma ≤ 100) + indireto residual; E4 registro automático de alterações entre projeções
- ✅ E5 BUG: projeção nova — custo dos meses futuros sem adm central e impostos (0002:496)
- ◐ (feito: o banco exige as justificativas de desvio para fechar E6; congelamento por linha E7 NÃO, guarda o total do mês) E6 fechar_mes deve validar justificativas no banco; E7 mês fechado congelado de fato (snapshot por linha, impostos com vigência retroativa barrados)
- ◐ (feitos: efeito produção e Realizado − PI por linha; Δ quantidade/indefinido separados NÃO) E8 decomposição Δ (= F20); E9 acumulado do ano P1/P2 + árvore GCC→CC; E10 filtros várias obras/serviço/GCC no RD
- ✅ (no Painel da obra) E11 "Resultado da obra" planejado × realizado mensal e acumulado + painel executivo (= F22)
- ◐ (feito: mão de obra direta e indireta prevista × paga por serviço E12; efeito produção de equipamentos por serviço E13, relatório por grupo de custo com terraplenagem + pavimentação como padrão E14; mão de obra direta por funcionário NÃO, por privacidade mostra só totais) E12 comparativos de mão de obra (indireta quadro previsto × pago; direta por funcionário); E13 equipamentos: efeito produção; E14 consumo de materiais + relatório terraplenagem/pavimentação por grupo
- ✅ E15 auditoria nas tabelas que faltam (plan_*, compra_parcelas, projecao_meses, justificativas, cadastros, folha_itens, ficha_linhas, chk_respostas, fin_remessas/retornos, comb_cartao insert)
- ◐ (feito: cancelamento de lançamento de custo com motivo, autor e data, sem volta; demais tabelas seguem com a trilha de auditoria) E16 exclusão lógica com motivo fora de compras (produção, apontamentos, medição, contrato, movimentos, colaboradores, chk; lancamentos_custo e fin_avulsos pedem motivo)
- ◐ (feitos: verificação em duas etapas por aplicativo autenticador, ativada por cada usuário, e senha de 10 caracteres com letras e números na criação de conta; obrigatoriedade por perfil e trava no servidor NÃO) E17 2FA para diretor e financeiro; política de senha
- ✅ (feitos: comprovante obrigatório no caixa e anexo nos lançamentos de terceiros, responsável, entregas de dinheiro e saldo em mãos E19, comprovante de pagamento ou recebimento anexado à baixa, anexos da medição do cliente) E18 anexos em lançamentos de terceiros/caixa, NF da medição e comprovante de pagamento; E19 caixa da obra: responsável, comprovante, prestação de contas
- ✅ E20 fluxo realizado por banco e saldo projetado por banco; E21 prazo médio de recebimento por cliente/obra
- ◐ (feitos: INSS retido na nota compensado na guia da folha E22, tributo federal por regime tributário da obra E23, retenções por cliente já existiam E24; E25 e E26 NÃO, precisam de definição) E22 INSS retido na NF compensado na guia; E23 regime tributário por obra usado no cálculo; E24 retenções por tipo de cliente; E25 sem faturamento: média ISS 3 meses ou 4%; E26 imposto do planejado por vigência mensal
- ✅ (feitos: depreciação mensal de equipamento próprio na contabilidade, com quadro anual E29, de-para por tipo de documento da compra E28, aba de apoio com pagar e receber em aberto no fim do mês E27; folha e impostos do mês ficam nas telas próprias) E27 contábil: aba Apoio (pagar/receber em aberto no fim do mês, folha, impostos); E28 de-para por tipo de documento; E29 depreciação de equipamento próprio
- ◐ (feito: importar planilha CSV em serviços, centros de custo, insumos, fornecedores e funções E30; taxa de administração central com vigência por obra E31; lubrificante e densidade com vigência NÃO, seguem por planejamento) E30 carga inicial de cadastros por planilha (importar no Crud); E31 parâmetros com vigência (adm central, lubrificante, densidade CBUQ)
- ◐ (feitos: ranking separado E33 e diferença contra PI E34; demais NÃO) E32 diretor lança em mês fechado com motivo sem reabrir; E33 ranking: estouros e economias separados; E34 diferença também contra Projetado I; E35 medicoes.nf_valor; E36 ganhos/perdas com valor; E37 quadro da projeção com custo/fat planejados e cor; E38 avulso do financeiro limitado; E39 auditoria: filtro de período, todas as tabelas, financeiro lê as suas; E40 Excel no celular; E41 arredondamentos; E42 backup (plano do Supabase); E43 medições de equipamento/terceiros no RD
- ☐ desejável: apoio para restauração; anexo na projeção

## F. Anexos (791-1084) — o que é novo em relação a A–D

- ◐ (feitos: imprimação, campos da terraplenagem, observação e foto do papel; TICKET separado NÃO) F2 ficha IMPRIMAÇÃO (e decidir TICKET separado); F3 terraplenagem: lado, equipamento de carga, estacas do corte; F4 fichas.obs e anexo (foto do papel)
- ✅ F8 ponto: foto da folha, conferência e divergências (ponto_folhas)
- ✅ F10 alimentação: taxa de entrega com autorização
- ✅ F15 equipamento: situação (parado/rodando/à disposição) e movimentos entre obras com medidor
- ◐ (feitos: lubrificante no apontamento e diesel real em R$; ideal × planejado por equipamento NÃO) F17 diesel ideal × planejado × real por equipamento, lubrificante no apontamento
- ◐ (feitos: efeito produção e Realizado − PI; acumulado do ano com P1/P2 e filtros NÃO) F20 RD: decomposição Δpreço / Δprodutividade / Δquantidade-indefinido; F21 acumulado do ano com P1/P2, filtros serviço/GCC/várias obras
- ✅ (no Painel da obra) F22 painel custo × medição × resultado por mês; medido × faturado × recebido + prazo médio
- ◐ (feitos: consumo de materiais em R$, mão de obra prevista × paga F23 e equipamentos por serviço planejado × realizado F24) F23 quadro de mão de obra indireta previsto × pago; F24 equipamentos por serviço planejado × praticado × medido; F25 consumo de materiais taxa planejada × real em R$
- ✅ F26 imóveis/alojamento (= D30)
- ◐ (feito: projeção por item do contrato com saldo a executar F27; comparação detalhada de versões F28, custo projetado por serviço e centro de custo; indireto por setor NÃO) F27 projeção por item/serviço/CC (projecao_itens), saldo a executar, indireto por setor; F28 comparação de versões detalhada
- ◐ (feitos: previsão física mensal e custo unitário por serviço; % físico no painel e levantamentos NÃO) F29 cronograma e previsão física mensal; F30 custo unitário por serviço e visões por tipo; F31 % físico no painel, levantamentos/cubação
- ◐ (feitos: equipamento na produção, média diária e saldo; produção por equipamento de carga NÃO) F32 producao.equipamento_id e resumo serviço × mês; F33 produção por equipamento de carga; F34 comparativo de produção: média diária, saldo
- ◐ (feito: espessura por linha na aplicação; estoque valorizado, vigência de equipe, setor e serviço na folha NÃO) F35 estoque valorizado e planejado × realizado diário; F36 espessura por linha na aplicação, teor % em taxas; F42 vigência da equipe do colaborador e setor; F44 serviço na tabela da folha; F45 chk.medidor_fim no diário
