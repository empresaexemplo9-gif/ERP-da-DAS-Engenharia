# Comparativo: especificação funcional × sistema EAR

Situação do sistema frente ao documento "Especificação funcional e roteiro de demonstração" (1.084 linhas, 12 módulos, 29 anexos),
depois da segunda auditoria, feita frase a frase. O histórico do que entrou em cada lote está em `revisao-especificacao.md`.

Legenda: ✅ atendido · ⚙ atendido como regra configurável (padrão igual ao comportamento de antes; a empresa muda em “Regras da empresa” ou no cadastro indicado) · ◐ atendido em parte (o texto diz o que falta) · ☐ em aberto · ⏳ depende do cliente ou de terceiros

**Posição em 20/12/2026, depois do lote 34 (quarta revisão independente com 94 defeitos corrigidos, pontos menores e backup externo diário; migrações 0109 a 0116 em produção).**

| Situação | Linhas deste comparativo |
|---|---|
| ✅ Atendido | 81 |
| ⚙ Atendido como regra configurável | 11 |
| ◐ Atendido em parte | 2 |
| ☐ Em aberto | 0 |
| ⏳ Depende do cliente ou de terceiros | 4 |

**Resumo.** A segunda auditoria apontou cerca de 150 pontos em aberto além dos que dependem do cliente. Foram resolvidos cerca de 140 em 22 lotes.
Uma terceira auditoria, com cinco leitores independentes cobrindo as 1.084 linhas e os anexos, apontou mais 45 lacunas (nenhuma estava nesta lista). As 45 foram fechadas (lotes 23 a 25).
Não há ponto em aberto sem dependência do cliente; 2 estão atendidos em parte (fotos na página do dono, à espera de um teste com foto real, e senha forte/2FA, checadas só na tela), e cerca de 25 definições dependem da DAS.

**Como foi conferido.** Cada lote tem teste de aceite no banco (84 roteiros em `tests/`), e as funções em produção foram comparadas com as testadas.
Em 24/12/2026 os 12 módulos foram ensaiados pelas telas a partir do sistema vazio e, em seguida, os fluxos que tinham ficado de fora (férias, 13º, rescisão, caixa da obra, cartão combustível, checklists, subempreiteiros, projeção e usuários); o resultado está na seção seguinte.
As telas foram abertas num navegador local com a obra fictícia DEMO-001; a função das fotos do checklist foi chamada já publicada; o site publicado não foi aberto nesta revisão, e parte das telas só foi conferida por compilação
(os casos estão indicados em cada lote de `revisao-especificacao.md`).

Em 31/12/2026 foi feito um diagnóstico geral do que está publicado, com nova comparação contra os dois documentos; a posição acima não mudou (nenhum ponto em aberto sem dependência do cliente). O diagnóstico, as melhorias aplicadas (telas baixadas sob demanda e migração 0155) e as recomendações estão na seção "Diagnóstico e melhorias (31/12/2026)" de `comparativo-funcionalidades-necessarias.md`.

## Ensaio pelas telas a partir do sistema vazio (24/12/2026)

Os 12 módulos foram percorridos pelas telas, na ordem do roteiro da especificação, numa cópia local do sistema com o mesmo código e as
mesmas migrações da produção, começando sem nenhum dado e entrando com o perfil de cada setor (diretor, engenheiro, controller,
administrativo da obra, DP, financeiro, administrador de equipamentos e apontador). Os números de cada passo foram conferidos com a
conta feita à mão pelas regras do documento. Ao final, todas as telas e abas dos oito perfis foram abertas de novo (122 telas e 272
abas) sem erro de página nem resposta recusada, e os 82 roteiros de aceite do banco passaram.

O site publicado não foi aberto com conta real neste ensaio: o acesso é dos usuários da DAS. O que está publicado é o mesmo código e
as mesmas funções do banco conferidas aqui (as funções alteradas em produção têm a mesma impressão digital das testadas).

| Módulo | O que foi feito nas telas | Resultado |
|---|---|---|
| M0 Cadastros | Revisão 0 do contrato (RPFO) com quantidades e aprovação do cliente; índices de reajuste lançados pelo financeiro; data-base da obra pelo diretor; grupo de reajuste no item | Revisão aprovada fica congelada; valor do contrato R$ 1.788.000,00 (3.000 m³ × 180 + 2.400 t × 520) |
| M1 Planejamento | Parâmetros, plano de ataque, recursos, envio, aprovação e congelamento, cópia e comparação de versões, custo unitário × preço por item, plano do ano seguinte pelo saldo | Regras de cálculo da seção 4.2 conferem; CBUQ R$ 434,89/t direto e R$ 505,08/t com indireto; plano de 2027 nasce com 2.310 t (2.400 − 90 medidas); um só plano aprovado por obra e ano |
| M2 Produção | Os quatro exemplos numéricos da seção 5.7 digitados nas fichas; ficha conferida lançada na produção; executado e não medido | 12 viagens × 16,38 m³ = 196,56 m³ e momento 904,176 m³·km; ticket 42,80 − 17,60 = 25,20 t; 25 t em 350 m² = 3,008 cm (fora da tolerância aparece em vermelho); bandeja = 1,20 kg/m²; 49,3 t não medidas = R$ 25.636,00, com previsão no contas a receber |
| M3 Equipamentos | Apontamento, ocorrência mecânica, fechamento da medição do mês, medição de locação com fatura do locador e desconto de parada, aprovação em dois níveis | Apontamento exige checklist de entrada; locação R$ 1.500,00 − R$ 100,00 = R$ 1.400,00 no contas a pagar; aluguel interno R$ 2.340,00 só no gerencial |
| M4 Compras | NF com dois itens e duas parcelas, anexo, devolução com motivo, aprovação do engenheiro e do diretor, compra em mês fechado | Sem anexo não segue; histórico com usuário e hora; entrada no estoque; parcelas no contas a pagar sem redigitar; mês fechado recusa a data e aceita com o mês de custo informado |
| M5 Pessoal | Exemplos de ponto da seção 8.5, envio e aprovação do ponto, folha, DGP, alimentação | Horas e extras iguais aos exemplos; folha conferida à mão (custo R$ 4.030,88); guias e líquido no contas a pagar; DGP só com documento |
| M6 Medições | Prévia do mês, sugestão pela produção, aprovação com NF, medição com reajustamento | Saldo do RPFO 2.400 → 2.310; fator 105,25 ÷ 100 = 1,0525; valor a preço inicial R$ 25.636,00 e reajuste R$ 1.345,89 em colunas separadas (total R$ 26.981,89) |
| M7 Fechamento | Realizado × Projetado I × Projetado II, justificativas, lançamentos de cada linha, reclassificação, fechamento e reabertura | Não fecha com justificativa pendente; reclassificação exige justificativa; mês fechado recusa lançamento novo; só o diretor reabre, com justificativa registrada |
| M8 Projeção | Nova projeção, realizado vindo do fechamento, saldo do contrato, considerações, salvar | Dezembro entra com o realizado do fechamento; projeção salva fica congelada no histórico |
| M9 Impostos | ISS do município, regras de retenção, apuração do mês, guia | Retenções sugeridas na NF (ISS 5% e IR 1,5%); alíquota efetiva 11,73%; a recolher R$ 2.447,64; guia no contas a pagar sem duplicar custo |
| M10 Financeiro | Conta bancária, programação, pagamento, recebimento, fluxo de caixa, extrato OFX e conciliação | Saldo do sistema igual ao do extrato (R$ 50.583,00) depois de conciliar e lançar a tarifa |
| M11 Contábil | Lançamentos automáticos, balancete, razão, exportação, gerencial × contábil, conta nova, de-para, validação pelo contador | Balancete fecha (débitos = créditos); diferença não explicada R$ 0,00; mudar o de-para muda a conta do lançamento sem redigitar |

**Corrigido neste ensaio** (migrações 0134 e 0135, em produção):

- Planejamento: serviço sem prazo (o custo indireto) ficava com 0% em todos os meses ao usar “Distribuir pelos meses”, e a projeção partia de um custo R$ 25.000,00 menor que o plano. Agora ele é repartido em partes iguais nos meses que o plano ocupa, a soma aparece em vermelho quando um serviço com custo está sem mês, e o plano não segue para aprovação nessa situação nem com mais de 100%.
- Planejamento e alimentação: quem digitava um campo e passava ao seguinte com Tab podia perder o valor anterior nas grades de distribuição mensal e de marmitas entregues. Cada campo agora grava só a sua coluna.
- Alimentação: em mês fechado a grade de marmitas aceitava digitar e respondia que o perfil não tinha permissão. Agora fica só para leitura e diz que o mês está fechado.
- Compras: o administrativo da obra não conseguia escolher o equipamento de destino da peça (a lista vinha vazia). Passa a usar a mesma lista curta das requisições.
- Contábil: o histórico do imposto sobre o faturamento saía com 40 casas decimais (no razão e no arquivo do contador). Agora sai “11,73% sobre o faturamento”; o valor lançado não mudou.
- Contrato: a tabela de quantidades por revisão ganhou a linha com o valor do contrato a preço inicial pela revisão vigente.
- Equipamentos: a orientação da medição de locação apontava para um quadro “acima” que fica abaixo na tela.

### Ensaio complementar: os fluxos que tinham ficado de fora (24 e 25/12/2026)

Os fluxos abaixo não tinham sido percorridos no ensaio dos 12 módulos. Foram feitos agora pelas telas, no mesmo ambiente local, com o
perfil de cada setor, e os valores foram conferidos com a conta feita à mão. Ao final, os 83 roteiros de aceite do banco passaram e
todas as telas e abas dos oito perfis foram abertas de novo sobre os dados do ensaio (122 telas e 290 abas), sem erro de página nem
resposta recusada. As sete funções do banco alteradas ou criadas em produção têm a mesma impressão digital das testadas.

| Fluxo | O que foi feito nas telas | Resultado |
|---|---|---|
| Lançamentos complementares do ponto (seção 8.7) | ADM lança 12 h a 50%, reembolso de passagem e de alimentação, gratificação e desconto, com memória de cálculo; envio, aprovação do engenheiro e folha pelo DP | Sem memória de cálculo não grava; folha confere: HE R$ 180,00, DSR R$ 34,62, bruto R$ 2.824,62, INSS R$ 214,14, IRRF R$ 10,60, líquido R$ 2.499,88, custo R$ 4.295,08 nos centros de custo certos |
| Férias | Cálculo com a média de variáveis sugerida pelas folhas, aprovação pelo DP | Bruto R$ 3.219,49, INSS R$ 285,16, IRRF R$ 58,71, líquido R$ 2.875,62; os 30 dias aparecem como férias no ponto; conta a pagar vence 2 dias antes do início |
| 13º salário | 1ª e 2ª parcelas dos dois colaboradores | 1ª parcela sem descontos (R$ 1.207,31 e R$ 147,50); 2ª com INSS (R$ 1.011,17 e R$ 125,37); custo só dos encargos |
| Rescisão | Dispensa sem justa causa com aviso indenizado, saldo do FGTS, ajuste manual com motivo, recibo e aprovação | Sem o saldo do FGTS não calcula; bruto R$ 4.177,78, multa do FGTS R$ 120,00; ajuste fica registrado com o motivo; colaborador passa a desligado; rescisão e FGTS rescisório no contas a pagar |
| Nota de alimentação (trava de 5%) | Duas notas com período: uma 3,3% e outra 10% acima do apurado no ponto | Sem período a nota não é aprovada; até 5% passa; acima de 5% só com justificativa registrada |
| Caixa da obra | Fundo fixo, entrega ao responsável, despesas com comprovante, reposição gerada e paga pelo financeiro | Despesa sem comprovante é recusada; o ADM não registra entrega; saldo em mãos R$ 724,50 e, depois da reposição paga, R$ 1.000,00 (corrigido neste ensaio) |
| Cartão combustível e alertas de diesel | Consumo padrão no cadastro, abastecimentos dentro e fora do padrão, extrato do cartão importado, placa não reconhecida, lançamento no apontamento, conferência | Consumo de 100 L/h contra padrão de 15 L/h avisa na tela e notifica engenheiro, controller e administrador de equipamentos; importar o mesmo extrato de novo não duplica; transação anterior à entrada do equipamento na obra é recusada; conferência cartão × apontado (514,5 L × 296 L) e 3,06 km/L |
| Checklists de entrada, diário e saída | Entrada com fotos e assinaturas, diário com item reprovado, saída com comparação | O diário não finaliza sem a foto do item reprovado e abre a ocorrência para a mecânica; a saída compara horímetro e tanque com a entrada, retira o equipamento da obra e abre ocorrência pela diferença de tanque |
| Subempreiteiros e carreteiros | Contrato com dois itens e retenções, aprovação do diretor, medição do mês puxada das fichas, link e assinatura do terceiro sem login, aprovação do engenheiro e do diretor | Quantidade acima do saldo do contrato é recusada; 971,28 m³·km × R$ 0,90 + 120 m × R$ 45,00 = R$ 6.274,15; retenções de 10% R$ 627,42; a pagar R$ 5.646,73 no financeiro sem redigitar; custo em fretes e em subempreitada; saldo do contrato R$ 45.475,85 |
| Projeção anual | Plano de 2027 pelo saldo, distribuição manual do saldo, percentual de custo diferente do de faturamento, recálculos, cópia do plano com produção e preço ajustados, duas projeções salvas | Soma acima de 100% é recusada; faturamento Jan R$ 576.360,00, Fev R$ 684.360,00, Mar R$ 480.480,00; custo conferido à mão; linha do tempo com a diferença para a anterior (−R$ 325.190,22 e −R$ 14.744,62); lista automática do que mudou, com observação em cada mudança, congelada junto com a projeção |
| Usuários e acessos | Conta nova (criada direto no banco local, como o serviço de autenticação faz), liberação pelo diretor, retirada do acesso | Conta nova fica pendente, sem menu e sem ler nenhum dado; o diretor é avisado; a pessoa liberada vê só as telas do setor na obra liberada e não consegue se promover; o diretor não remove o próprio acesso total; tudo na auditoria |

**Corrigido neste ensaio complementar** (migração 0136, em produção):

- Caixa da obra: a reposição paga pelo financeiro não entrava no “dinheiro entregue”, e o saldo em mãos da obra ficava abaixo do real até alguém registrar a mesma entrega à mão; no financeiro, o “disponível no caixa” voltava ao fundo cheio assim que o título era gerado, antes do pagamento. Agora o pagamento (parcial ou final) entra sozinho, o estorno desfaz, a obra vê a lista das reposições pagas e o financeiro vê o que falta repor, o que aguarda pagamento e o saldo em mãos.
- Planejamento: o plano criado pelo saldo do contrato nascia com o faturamento zerado; se ninguém usasse “Puxar faturamento do contrato”, era aprovado e congelado assim. Agora já nasce com o faturamento do saldo, e o envio avisa quando um serviço tem custo e não tem faturamento.
- Planejamento: o faturamento do plano usava o índice de janeiro do ano do plano; feito em dezembro ou no começo de janeiro, com esse índice ainda não lançado, o preço saía sem reajuste nenhum. Agora vale o último índice lançado até janeiro.
- Projeção: serviço do contrato sem faturamento no plano recebia o custo mensal cheio em todos os meses em aberto (no ensaio, R$ 18,5 milhões para um plano de R$ 1,2 milhão). Agora o custo acompanha o percentual do saldo distribuído em cada mês.
- Projeção: a produção média real “dos últimos 3 meses”, ao lado da produção por dia, olhava só o ano da projeção e vinha vazia na projeção feita no começo do ano. Passa a incluir o ano anterior.
- Terceiros: as retenções (ISS, INSS e caução) só podiam ser informadas ao criar o contrato. Agora podem ser corrigidas em “Editar dados” enquanto o contrato está em rascunho.
- Equipamentos: títulos mostravam o mês como “2026-12”; passam a mostrar “Dez/2026”, como o resto do sistema.

**Ainda não exercitado:** o cadastro pela tela “Criar conta” e a troca de senha por e-mail no site publicado, que dependem do serviço de
autenticação e do serviço de e-mail da produção (não foi criada conta em produção para testar; na cópia local o cadastro foi simulado
direto no banco); a leitura de documentos por IA, que depende da chave a ser informada pela empresa; a integração com bomba e balança,
que depende das informações do fabricante.

### Telas abertas mesmo sem obra cadastrada (25/12/2026)

No site publicado, com a plataforma vazia para o uso real (nenhuma obra cadastrada), 28 das 32 telas mostravam só o formulário
“Cadastre a primeira obra”, e quem ainda não tinha obra liberada via só um aviso. Os registros do servidor não tinham nenhum pedido
recusado nem gravação: o sistema estava de pé, mas as telas e as ferramentas não apareciam.

Agora (migração 0137, em produção) as telas abrem sempre, com as abas, as tabelas e os botões de cada uma:

- Sem obra, a tela abre vazia, com uma faixa no alto que explica o motivo. Quem tem acesso total cadastra a primeira obra ali
  mesmo, sem sair da tela; os demais veem a quem pedir a liberação.
- Nada é gravado sem obra: o pedido de gravação é recusado antes de sair do navegador, com a frase “Ainda não há obra cadastrada…”.
  O que não depende de obra (empresa, insumos, fornecedores, funções, bancos, usuários) grava normalmente.
- Ponto, alimentação e folha montavam a data “null-01” quando a obra não tinha configuração de ponto; sem configuração vale o
  mês civil.

Conferido na versão de produção (a mesma que é publicada), com o banco local vazio como o da produção e com os dados do ensaio:
122 telas e 290 abas dos oito perfis nos dois estados, sem erro de página; 84 roteiros de aceite.

**Observações deixadas como estão, para decisão da DAS:** horas de manutenção digitadas no apontamento não abrem ocorrência mecânica
sozinhas (a ocorrência nasce do checklist com item reprovado ou do lançamento manual); na aprovação da medição, o valor da NF em
branco vale o calculado, mas a lista continua oferecendo “informar valor da NF”; a medição mostra o fator e os valores, não o preço
unitário reajustado.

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
- ⚙ Configurável: centros de custo (numeração, nome e grupo editáveis no cadastro); controller vê pessoal ou não; diretor aprova ou não o nível do engenheiro; usuário ligado ao funcionário, com bloqueio opcional no desligamento; verificação em duas etapas obrigatória por perfil, imposta no banco.

## 2. Planejamento (spec 174–215)

- ✅ Plano de ataque, recursos por dia, por unidade e por mês, distribuição mensal com custo e faturamento acumulados, resumo por serviço e centro de custo.
- ✅ Duplicar o plano e criar o plano do saldo sem perder campos (lubrificante, leis sociais, mês de início, parâmetros, físico mensal, vínculos, setor e dados de equipamento).
- ✅ Parâmetros técnicos do plano, usados como padrão nas fichas do apontador.
- ✅ Quantidade total por recurso; geradores de diesel e lubrificante, salário com horas extras e leis sociais, locação com garantia, frete e mobilização.
- ✅ Linha de equipamento com forma de locação, garantia e consumo; quadro de horas e litros previstos.
- ✅ Quadro de pessoal por função e mês com horas extras previstas; indireto por setor e por centro de custo.
- ✅ Faturamento pelo saldo a medir ou pela quantidade planejada; resultado por item do contrato; rentabilidade por serviço na comparação de versões. O plano criado pelo saldo já nasce com o faturamento do saldo, pelo último índice de reajuste lançado até janeiro; o envio avisa quando há serviço com custo e sem faturamento.
- ✅ Setor também no cadastro das equipes.
- ⚙ Configurável: imposto do planejado (digitado ou pelo módulo de impostos); negociações de preço registradas por obra, com aprovação do diretor (se a regra exigir) e aplicação do preço a um recurso do planejamento ou da projeção em rascunho; cronograma dos serviços do plano por data de início; cubação por estaca como ficha (áreas de seção).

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
- ⚙ Configurável: liberação de frente pela topografia sem controle, só com aviso ou bloqueando a produção, com o registro das liberações por serviço e frente.
- ⚙ Configurável: hora extra por unidade produzida, por equipe e mês, com limite de alerta definido pela empresa.
- ⏳ Layout final das fichas dos anexos 21 a 23: depende dos modelos em branco da DAS.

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
- ✅ Fotos na página de validação do dono: botão na página pública e função no servidor que entrega links temporários a quem tem o link do checklist. Testado no site publicado com uma foto real (enviada, exibida e depois retirada).
- ⚙ Configurável: desconto por parada mecânica por equipamento (franquia de horas e percentual da hora); a medição já sugere o desconto.
- ◐ E-mail automático ao dono: função de envio publicada e botão na tela, mas só envia depois de a empresa contratar o serviço de e-mail e informar a chave e o remetente; até lá continua o e-mail manual.

## 5. Compras e estoque (spec 361–405)

- ✅ Compra com dois níveis de aprovação, parcelas, anexo obrigatório, mês de custo, importação de XML, reclassificação e cancelamento com motivo.
- ✅ Estoque por depósito com saldo, transferências, inventário e justificativa; insumo de estoque só segue com destino físico.
- ✅ Custo posto obra com frete marcado no item.
- ✅ Rotas de frete (fornecedor → depósito, distância, DT fixa, preço por km) e frete esperado ao lado do frete lançado.
- ⚙ Configurável: compra vira custo pendente já no lançamento ou só no envio; nota de mês fechado entra no mês aberto ou exige reabertura pelo diretor.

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
- ⚙ Configurável: banco de horas por dia da semana (as primeiras horas extras do dia vão para o banco). A regra exata do banco de 3,5 h da DAS ainda precisa ser confirmada; o que existe é esta forma geral.
- ✅ Incidências das rubricas (INSS, IRRF, FGTS, DSR, 13º e férias) usadas no cálculo da folha e da média de variáveis.
- ✅ Nota de alimentação dividida entre os serviços pelas refeições do período, enquanto a compra não seguiu para aprovação.
- ✅ DP marca a documentação da admissão como conferida (em registro), com aviso à obra.
- ⚙ Configurável: quem marca “não se aplica” no checklist admissional; adicional noturno próprio por equipe (vigilância); tipos de dia restritos a perfis; refeições a que cada grupo tem direito e teto de refeições por dia.

## 7. Medições e terceiros (spec 577–599)

- ✅ Medição do cliente com prévia, aprovação, NF e valor da nota; saldo por item; reajuste por índice.
- ✅ Contratos e medições de subempreiteiros com aprovação, retenções e conta a pagar; quantidade sugerida pela produção e pelas viagens. Retenções corrigíveis enquanto o contrato está em rascunho.

## 8. Fechamento mensal (spec 600–650, anexos 10 e 14)

- ✅ RD do mês por serviço e centro de custo com Projetado I e II, justificativas, fechamento e reabertura; RD por grupo de custo.
- ✅ RD do ano: acumulado e 12 meses na árvore serviço → grupo → centro de custo; consolidado de várias obras com filtros.
- ✅ Detalhe com fornecedor e anexo; lista do mês das medições de equipamentos e de terceiros.
- ✅ Alíquotas de imposto não alcançam mês fechado; diretor grava em mês fechado com justificativa, sem reabrir.
- ✅ Abertura até o lançamento de origem: no RD do mês, no RD por grupo, no quadro anual, no RD do ano (por centro de custo), no resultado da obra e nos lançamentos e razão contábeis (documento de origem).
- ⚙ Configurável: “projetado” do RD (mês e ano) pelo planejamento ou pela última projeção salva. O RD mostra o efeito de quantidade (Projetado II − I) e o restante (realizado − Projetado II: preço, consumo e indefinido).
- ⏳ Validação de Projetado I e II com um mês real fechado pela DAS.

## 9. Projeção anual (spec 651–680, anexos 12 e 13)

- ✅ Projeção por versões, meses realizados e projetados, saldo por item com distribuição, custo por centro de custo.
- ✅ Cópia editável do planejamento (produção por dia com a média real dos últimos 3 meses, incluindo o ano anterior; preços, recursos, serviços), custo do saldo por ela e registro do que mudou em relação ao plano.
- ✅ Percentual de custo separado do de faturamento; indireto residual até dezembro; executado e não medido sem custo em dobro. Serviço do contrato sem faturamento no plano tem o custo levado pelo percentual do saldo de cada mês.
- ✅ Registro do que mudou em relação à projeção anterior, com observação; ganhos e perdas com valor; anexos; quadro com acumulados e comparação com o plano.
- ✅ Comparação entre duas versões salvas da projeção: itens do saldo, lucratividade e, serviço a serviço e recurso a recurso, o que foi incluído, retirado ou alterado.
- ⚙ Simulação de reequilíbrio: saldo a medir pelo fator de reajuste de uma data escolhida contra o fator de hoje, pelos índices cadastrados. Outra regra de reequilíbrio depende da DAS.

## 10. Impostos, financeiro e contábil (spec 681–745)

- ✅ Impostos por município e regime, retenções, guias; contas a pagar e a receber, programação, baixa total e parcial, comprovante, conciliação, fluxo de caixa com projetado.
- ✅ Contabilidade: plano de contas, lançamentos, balancete, razão, de-para, depreciação, apoio e retenções por NF.
- ✅ Título avulso cancelado com motivo; prazo médio de recebimento por cliente e obra.
- ✅ Financeiro só lança título avulso de guia, reposição de caixa ou adiantamento; outra natureza, só o diretor.
- ⚙ Configurável: ISS pelos municípios, fixo (4% por padrão) ou pela média retida em 3 meses; alíquota total própria da obra; layout do arquivo do contador; empresas e CNPJs do grupo, com a empresa que fatura cada obra, e contabilidade (balancete, razão e lançamentos) e financeiro (contas a pagar e a receber, fluxo de caixa e bancos) por CNPJ.
- ⏳ Validação do plano de contas pelo contador.

## 11. Regras gerais e requisitos não funcionais (spec 746–790)

- ✅ Auditoria de criação, alteração e exclusão; exclusão com motivo em nove tabelas; perfis e acesso por obra em todas as tabelas.
- ✅ Só dados fictícios no ambiente de demonstração (obra DEMO-001).
- ✅ Exclusão com motivo: compras, lançamentos de custo e títulos são cancelados; nos demais documentos e cadastros (31 tabelas) a exclusão exige motivo e guarda o registro inteiro na auditoria. Linhas de rascunho (recursos do plano, itens de ficha, parâmetros) excluem direto, com registro na auditoria.
- ◐ Senha forte: checada só na tela (a política de senha do serviço de banco depende da empresa). A verificação em duas etapas pode ser tornada obrigatória por perfil e é imposta no banco.
- ✅ Parâmetros com vigência (leis sociais, lubrificante, densidade do CBUQ), sem alcançar mês fechado; sem cadastro, vale o planejamento do ano.
- ✅ Arredondamento na gravação: moeda com 2 casas, quantidades e preços unitários com até 4 (vale para o que for gravado daqui em diante).
- ✅ Backup: cópia diária externa de dados e anexos, sem plano pago do banco (lote 34; ver `docs/backup-e-restauracao.md`). Restauração dos dados ensaiada com o backup real em 20/12/2026; falta ensaiar dentro de um projeto do serviço de banco (logins e reenvio dos anexos).
- ⏳ Política de senha do serviço de banco; contratação do serviço de e-mail; aplicativo offline (fase posterior).

## Terceira auditoria: pontos fechados por último (lote 25)

- ✅ Lista diária de alimentação por fornecedor: uma lista para cada fornecedor, só com as refeições que ele fornece e o preço combinado; escritório nominal à parte e campo por equipe, com assinatura por refeição.
- ✅ Transporte de massa em t·km no resumo de carreteiros, na medição sugerida e no relatório de viagens (por faixa).
- ✅ DGP de hora extra calculado como a folha: salário mais insalubridade ou periculosidade, percentual da obra e DSR do período de referência. O serviço do custo continua sendo o do cadastro atual do colaborador.
- ✅ Marmitas: mapa do mês por fornecedor; quando o valor das marmitas difere do ponto além da tolerância, a nota do período não é aprovada sem acerto ou justificativa.

## Revisão independente contra os dois documentos (25/12/2026)

Cinco leituras independentes, requisito por requisito, dos dois documentos do cliente (a especificação com os 29 anexos e
"Funcionalidades necessárias" com as fichas e a planilha-modelo) contra o código e o banco. Saíram 74 apontamentos; cada um foi
conferido no texto do documento e no sistema antes de virar mudança. O que foi implantado nesta rodada:

**Planejamento (seção 4)**
- Roteiro em 11 passos na tela (dados e parâmetros, plano de ataque, equipamentos, equipe, materiais, terceiros, mobilização,
  indiretos, resumo, custo unitário × preço, distribuição mensal), com navegação entre os passos.
- Diesel e lubrificante calculados sozinhos a partir da linha do equipamento (consumo L/h × horas × preço do diesel do plano; lubrificante
  = % do diesel). As linhas acompanham qualquer mudança do equipamento, do preço ou do percentual e somem se o equipamento sair.
- Recursos puxam os cadastros: equipamento (aluguel, garantia, consumo padrão), função (salário de referência) e insumo (preço, unidade, CC).
- Horas extras previstas por dia ou por mês, com a função do cadastro; mobilização por viagens de prancha × preço por viagem.
- Teor de CAP por faixa (B e C) nos parâmetros e no alerta da ficha de usina; imposto do plano nasce com a alíquota do módulo de impostos.
- Ao digitar o percentual de um mês, a quantidade física e os dias trabalhados do mês são recalculados; quadro "Folha prevista por mês".

**Equipamentos e diesel (seção 6)**
- Corrigido: o relatório de consumo dividia litros por km para veículo por odômetro e comparava com o padrão em km/L. Agora o consumo sai
  em km/L (veículo) ou L/h (máquina), na mesma unidade do cadastro, e a pendência "consumo fora do padrão" conta quem faz menos km por litro.
- Checklist de entrada e de saída: ao finalizar, o e-mail vai sozinho ao dono (quando o serviço de e-mail da empresa estiver configurado),
  para um ou vários endereços, com data, horímetro, tanque, itens NÃO OK, fotos e o link para validar ou contestar.
- O prazo de "validado por falta de resposta" só corre depois de um envio registrado ao dono; checklist nunca enviado fica "falta enviar".
- Última medição de locação: não segue sem o checklist de saída enviado ao dono; se o dono contestou, o diretor só aprova registrando
  como a contestação foi tratada.
- Centro de custo da locação sugerido pelo tipo do equipamento (veículo leve, caminhonete, comboio → CC0026; máquinas → CC0033).
- Produção × horas extras: destaque também para hora extra alta com produção abaixo da metade da média da frente.

**Compras e pessoal (seções 7 e 8)**
- Negociação de preço (locação, agregado, frete): pelo padrão, só vale depois da aprovação do diretor (regra configurável).
- Transferência entre obras pedida pela obra (ADM ou engenheiro) e executada pelo DP, no mesmo modelo do pedido de demissão.
- Painel do DP com a situação de todas as obras na competência: ponto, folha, admissões, demissões e transferências pedidas, DGP.
- Avisos: ao DP quando a obra aprova o ponto e quando o engenheiro aprova um DGP; ao engenheiro quando o ponto é enviado; ao ADM nas devoluções.
- Nota de alimentação: a diferença contra o apurado no ponto trava a aprovação para os dois lados (acima e abaixo), até a justificativa.
- Contrato do alojamento com o campo "uso" do imóvel.

**Fechamento e relatórios (seções 10 e 15)**
- Decomposição da diferença por linha em Δ custo unitário, Δ produtividade e Δ indefinido, além do Δ quantidade (Projetado II − Projetado I).
- Botão PDF em todas as telas (impressão do navegador com cabeçalho de tela, obra e data), ao lado do Excel.

**Fichas e materiais ("Funcionalidades necessárias")**
- Fichas de óleo de queima (saída) e de areia (entrada) movimentam o estoque ao conferir, e a reabertura desfaz o movimento.
- Temperatura na descarga na ficha de aplicação; entrada por ticket filtra o serviço pelo material; ficha de abastecimento em branco para imprimir;
  autorização de requisição aprovada enviada por WhatsApp ou e-mail.

**Conferido e mantido como está**
- Requisição com um nível de aprovação (o segundo documento pede "solicitação, aprovação e emissão"); alçada configurável.
- "Não se aplica" no checklist de admissão: só DP e diretor nos documentos obrigatórios; os condicionais a obra também marca.
- Hora extra a 50% em dia útil e sábado e 100% em domingo e feriado, com carga e horário por dia da semana: já configuráveis por obra.
- Executado e não medido: campo "mês previsto de medição" na produção e relatório próprio.
- Exclusão: o registro é apagado com motivo obrigatório e a linha inteira fica guardada na auditoria (forma diferente de "exclusão lógica", mesmo efeito de rastreio).

**Segundo pacote da revisão (fichas, estacas e importação)**
- Fichas do apontador, iguais ao papel enviado: coluna "Observação" por linha em doze fichas; a ficha de reparo ganhou trecho, equipamento
  e operador; a de reciclagem aceita o serviço por linha e o cimento em sacos (peso do saco no cabeçalho, 50 kg por padrão); a folha em
  branco de BGS sai com 30 linhas.
- Estacas fora dos limites da obra: o lançamento de produção com estaca antes do início ou depois do fim cadastrados na obra aparece em
  Divergências como "Estacas fora dos limites da obra", com o quanto passou (migração 0142, teste em `tests/aceite_secao12.sql`).
- Importação de planilhas (cadastros, colaboradores e integrações por arquivo): aceita a planilha do Excel (.xlsx) direto, além do CSV.

**Terceiro pacote da revisão (fichas de campo, fechamento, equipamentos, painel e fluxo de caixa)**
- Ficha de controle de pesagem: ganha saída da usina, chegada no trecho, retorno e observação por linha, com o aplicado (líquido − retorno);
  ao conferir, com fornecedor, material e depósito escolhidos, cada pesagem vira uma entrada no estoque por ticket (ticket repetido do
  mesmo fornecedor é recusado; reabrir a conferência desfaz as entradas, a não ser que já estejam juntadas a uma nota).
- Ficha de aplicação de CBUQ: com a estaca e o afastamento da usina no cabeçalho, cada carga mostra a distância e o momento de transporte;
  o transporte da massa (carreteiros e relatório de viagens) passa a pagar a distância de cada ticket, e não uma distância única por ficha.
- Ficha de TSD refeita como no papel (data por linha, frações de estaca, brita 1 e brita 0, três banhos de RR-2C, quantidades pesadas e medidas).
  Imprimação aceita a taxa em kg/m² com a densidade do ligante; reparo e fresagem aceitam a espessura em cm ou em m e avisam valor fora do comum.
- Obra localizada por quilômetro: as fichas e o lançamento de campo mostram "Km" no lugar de "Estaca" e gravam em estaca para os relatórios;
  a liberação de frente da topografia também é convertida.
- Fechamento do mês: material comprado diferente do aplicado sem justificativa passa a ser pendência do fechamento, com o código dos materiais
  (a justificativa é lançada em Materiais e estoque → Comprado × aplicado; regra "Fechamento do mês cobra a justificativa da sobra de
  material", ligada por padrão; continua possível fechar com ressalva).
- Equipamento pago por hora: a medição de locação paga as horas trabalhadas mais as horas à disposição da obra, até a jornada diária dos
  equipamentos, como na coluna "Horas pagas" da planilha-modelo; à disposição do proprietário não paga (regra "Equipamento por hora: pagar
  as horas à disposição da obra", ligada por padrão).
- Painel dos relatórios: CBUQ por dia com asfalto e variação de massa do CBUQ, (aplicada − prevista) ÷ prevista, pela espessura de projeto.
- Fluxo de caixa: cada valor da tabela abre os títulos que o formam, com acesso ao detalhe do título.
- Migrações 0143 a 0146; testes novos em `tests/aceite_fichas_pesagem_cbuq.sql`, `tests/aceite_fechamento_sobra_material.sql`,
  `tests/aceite_equip_horas_pagas.sql` e `tests/aceite_painel_cbuq.sql`. Bateria de aceite do banco: 92 arquivos, todos passando. Nove
  testes antigos que fecham o mês passaram a lançar a justificativa da sobra antes de fechar, como o engenheiro faz na tela.
- Conferido pelas telas no ambiente de ensaio (fichas, fechamento, regras, painel e fluxo de caixa). Não conferido com login no site publicado.

**Quarto pacote da revisão (impostos, fechamento, contábil, projeção e painel)**
- Retenções na fonte por tipo de cliente: a obra ganha o campo "Tipo de cliente" (órgão federal, estadual, municipal, concessionária ou
  empresa privada) e a regra de retenção pode valer para um tipo. Prioridade na sugestão: regra com o nome do cliente, depois a do tipo,
  depois a geral.
- RD do mês: filtros de serviço e de grupo de custo no quadro Realizado × Projetado I × Projetado II, com o subtotal do filtro e o total
  do mês mantido. A consolidação de várias obras continua no RD do ano.
- Arredondamento: valor da nota e retenções da medição, pagamentos parciais, movimentos de conta, juros, multa e desconto das baixas,
  boletos, reposição de caixa, requisições e ajustes de medição de terceiros passam a gravar com 2 casas; quantidade da medição de
  terceiros com até 4.
- Apoio à contabilidade: bloco "Folha do mês por rubrica" (proventos, descontos, encargos da empresa, totais e férias, 13º e rescisões
  aprovados), sem valor por pessoa, com exportação. Visível para o financeiro e o diretor.
- Projeção: ao gerar os itens de saldo, a parte já executada e ainda não medida é sugerida no mês previsto de medição informado pelo
  engenheiro na produção; o resto do saldo segue o planejamento. O engenheiro continua podendo alterar os percentuais.
- Taxa de ligante: a tolerância entre a taxa aplicada e a de projeto virou regra ("Tolerância da taxa de ligante e de agregado", 10% por
  padrão); a ficha avisa por ela e o painel dos relatórios conta os trechos fora da tolerância nas pendências.
- Cubagem do caminhão: campo "Hora da medição", como na ficha em papel.
- Migrações 0147 e 0148; testes novos em `tests/aceite_retencoes_tipo_cliente.sql`, `tests/aceite_folha_rubricas.sql` e
  `tests/aceite_projecao_nao_medido.sql`, mais casos em `tests/aceite_painel_cbuq.sql`. Bateria de aceite do banco: 95 arquivos, todos
  passando (o teste de saldo da projeção passou a esperar o executado no mês previsto de medição).
- Conferido pelas telas no ambiente de ensaio (fechamento, regras, impostos, contábil, relatórios e cadastro da obra). Não conferido com
  login no site publicado.

**Avaliado nesta revisão e mantido como está**
- Mês fechado: a exceção do diretor é a reabertura do mês com motivo registrado e as funções próprias (reclassificação, mês de custo da
  compra); não foi criada exceção por tabela.
- Financeiro sem lançamento próprio: o financeiro só cria guia, reposição de caixa e adiantamento; qualquer outro título avulso é do diretor.
- Imposto do RD: calculado sobre o faturamento do mês (nota emitida ou prévia) pelas alíquotas da obra, como pede a especificação.
- Material por nota com transporte da obra: lançado como entradas por ticket (uma por viagem) e depois juntado à nota.
- Dois fatores para diretor e financeiro: continua como regra que a empresa liga em Regras, para não bloquear quem ainda não tem o
  aplicativo autenticador configurado.

**Depende de definição ou de terceiros (segue na lista de definições pendentes)**
- Nomes dos centros de custo de avarias e desgaste; eSocial oficial (certificado e homologação); arquivo bancário (homologação do banco);
  dois fatores obrigatório por perfil (hoje é regra que a empresa liga); divisor fixo da locação mensal (a planilha marca como hipótese);
  envio automático do resumo diário em horário fixo (o documento não define o horário).

## Limites conhecidos, já informados

Arquivos do eSocial são rascunhos; a remessa bancária precisa de homologação do banco; as guias são estimativas;
as tabelas de folha, as rubricas e o plano de contas estão marcados como exemplo até a conferência do DP e do contador.
