# Revisão da especificação (segunda auditoria)

Releitura completa da especificação (1.084 linhas, 12 módulos e 29 anexos) contra o sistema em produção, feita seção por seção.
O comparativo anterior olhava os requisitos principais; esta revisão desceu a cada frase e encontrou cerca de 150 pontos em aberto,
além dos que dependem de definição do cliente. Este documento registra, lote a lote, o que foi resolvido. A situação atual por módulo está em `comparativo-especificacao.md`.

## Resolvido nesta revisão

**Planejamento e produção**
- Duplicar o planejamento e criar o plano do saldo levam todos os campos: lubrificante, leis sociais, mês de início, parâmetros, físico mensal e vínculos de insumo, equipamento e função.
- Os materiais das fichas do apontador (CAP, agregados, cimento, brita, emulsão, ligante) baixam o estoque e entram no comparativo de consumo plano × campo; uma ficha pode levar vários materiais.

**Alçadas e cadastros**
- O valor de aluguel interno do equipamento próprio só é definido pelo diretor.
- Revisão de contrato aprovada pelo cliente fica congelada; o preço inicial de item já medido não muda.
- O ADM de equipamentos anexa a nota da compra de peças e escolhe o operador sem enxergar dados pessoais.
- O DP programa o pagamento da folha e das guias; o restante continua com o financeiro e o diretor.

**Pessoal**
- DGP pago na próxima folha: custo e encargos ficam no mês em que o erro ocorreu, a folha que paga não conta de novo, hora extra continua hora extra (com DSR) e o DGP passa a “pago” quando a folha fecha.
- Recibo do eSocial também no desligamento.
- Equipe do dia gravada no ponto: trocar a equipe do colaborador não altera relatórios nem preço de alimentação de datas passadas.

**Equipamentos**
- Todo equipamento presente na obra gera custo: garantia mínima ou mensal mesmo sem hora trabalhada; o mensal é proporcional aos dias na obra, também para o próprio.
- A saída da obra exige o checklist de saída, e a leitura dele limita o medidor apontado.
- A medição de locação mostra “validado por falta de resposta” quando o prazo do dono venceu.

**Compras, fechamento, impostos e financeiro**
- Insumo de estoque só segue para aprovação com destino físico (depósito ou equipamento).
- O detalhe do RD mostra fornecedor e documento anexado também nos lançamentos de terceiros, caixa e alojamento.
- Alíquotas de imposto não alcançam mês fechado: a antiga só pode ser encerrada e a nova começa no primeiro mês em aberto.
- Título avulso é cancelado com motivo (quem e quando), nunca excluído; alocações, extrato e fotos de checklist passam a ser auditados.
- Valor da NF emitida na medição: depois da emissão, faturamento, impostos e contas a receber seguem o valor da nota.
- Produção e apontamento de equipamento só são excluídos com motivo, que fica na auditoria com o registro inteiro.
- Projeção: o saldo já executado e ainda não medido entra só como faturamento, sem repetir o custo.

**Projeção, ponto e telas (lote 4)**
- Projeção: registro do que mudou em relação à anterior, item a item, com observação; ganhos e perdas com valor estimado; anexos (planilha de soluções) com fonte e versão; custo indireto correndo do mês atual até dezembro; quadro com lucratividade %, custo e faturamento acumulados, linhas do planejamento e meses realizados destacados.
- Prazo médio de recebimento por cliente e obra.
- Folha de ponto em branco com mês de referência, função, produtividade para preencher e rodapé com o administrativo; resumo do ponto com função, 100% dentro do limite e passagens separadas dos outros reembolsos.
- Cartão combustível com lançamento manual; ocorrência com data e hora reais de parada e liberação; importação da frota por planilha.

**Transferência e custos de terceiros (lote 5)**
- Transferência entre obras: a folha do mês sai pela obra de destino e o custo é dividido entre as duas obras pelos dias de ponto de cada uma; a transferência leva a equipe de destino e não aceita data futura.
- Custo de terceiro lançado à mão e aluguel de alojamento passam por engenheiro e diretor antes de ficarem liberados para pagamento.

**Fechamento mensal (lote 6)**
- RD do ano na árvore Serviço → grupo → centro de custo: acumulado até o mês (realizado, Projetado I e II, diferenças e %) e os 12 meses lado a lado.
- RD consolidado de várias obras, com filtros por serviço e por grupo.
- Lista do mês das medições de equipamentos e de subempreiteiros, com bruto, descontos e valor final.

**Ponto e folha (lote 7)**
- Limite de horas extras próprio para a folga trabalhada, separado do de domingo e feriado.
- Horas acima do limite podem ser pagas como hora extra (padrão), levadas ao banco, ou pagas como premiação ou gratificação (mesmo valor, fora das horas extras e sem DSR).
- Média de horas extras, adicional noturno e DSR das folhas fechadas dos últimos 12 meses: entra automaticamente no 13º e é sugerida no cálculo de férias e rescisão.
- Produtividade da equipe no dia (início e fim do trabalho produtivo) e motivo de não produzir, lançados no ponto e mostrados no relatório de produção × horas extras.

**Ponto e alimentação (lote 8)**
- Horas extras e horas acima do limite por equipe, mês a mês, ao lado da produção da frente.
- Marmitas entregues lançadas por equipe e dia, com a diferença para as refeições marcadas no ponto.
- Lista nominal diária de alimentação para assinatura, por equipe, com preço combinado e o aviso de que consumo sem nome e assinatura não é pago.
- Justificativa do engenheiro para ajuste lançado depois do fechamento do mês.

**Carreteiros (lote 9)**
- Cadastro de veículos de terceiros: placa, prefixo, volume da caçamba, transportador e forma de pagamento (momento de transporte, viagem, diária ou hora).
- Ficha de viagens escolhe o veículo do cadastro e preenche placa, contratada e capacidade; campo de horas trabalhadas para pagamento por hora.
- Resumo de carreteiros calcula o valor pela modalidade de cada veículo, com dias e horas.
- Relatórios do mês por cascalheira, jazida ou destino e por equipamento de carga (m³/h).
- Medição do contrato do transportador ou subempreiteiro sugere a quantidade do mês a partir das fichas de viagens e da produção.

**Produção (lote 10)**
- Produção do ano × físico planejado, por serviço e mês: previsto, realizado, dias trabalhados, média por dia contra a produção diária do plano, avanço acumulado e saldo; justificativa do desvio pelo engenheiro.
- Relatório de executado e não medido, com quantidade, valor e mês previsto de medição.
- Ficha de microrrevestimento (área, agregado, emulsão, fíler, taxas de campo × projeto e espessura estimada); taxa em kg/m² na ficha de aplicação de CBUQ.

**Planejamento (lote 11)**
- Parâmetros técnicos do plano (densidade e espessura do CBUQ, tolerância, teor de CAP, taxas de imprimação e TSD, densidade e espessura do micro), que viram o padrão das fichas do apontador.
- Quantidade total de cada recurso no plano (horas de equipamento, diárias, quantidade de material).
- Geradores de linhas para frete de material (distância × preço, com DT mínima e parcela fixa) e para mobilização e desmobilização.
- Custo e faturamento acumulados na distribuição mensal.
- Por item do contrato: faturamento do saldo, custo do saldo e resultado do item, com total.
- Comparação de versões com a rentabilidade de cada serviço.

**Planejamento, complementos (lote 12)**
- Linha de equipamento com forma de locação, garantia mínima e consumo em L/h; quadro com horas no plano, horas por mês e litros previstos.
- Horas extras previstas por pessoa e quadro de pessoal por função e mês, com as horas extras do mês.
- Setor do custo indireto e custo indireto mensal por setor e por centro de custo.
- Faturamento do plano pelo saldo a medir ou pela quantidade planejada do serviço.

**Equipamentos e diesel (lote 13)**
- Lubrificante valorizado pelo preço por litro da obra.
- Relatório por equipamento, serviço e mês: horas, paradas com os motivos, diesel, lubrificante e manutenção.
- Comparativo por serviço com o medido (locação aprovada), o desvio dividido em efeito do preço e efeito das horas, e diesel e manutenção ao lado.
- Medição de locação mostra o valor unitário e o tanque na entrada e na saída, com aviso de acerto de diesel com o locador.
- Pedido de carga do tanque registrado na tela de estoque; o ADM de equipamentos é avisado quando o abastecimento deixa o tanque abaixo do mínimo.
- Leitura final do medidor no checklist.

**Equipamentos, compras e cartão (lote 14)**
- Na compra, escolher o equipamento sugere o serviço onde ele está alocado e permite ligar o item a uma ocorrência aberta; a ocorrência mostra o total de peças e serviços comprados.
- Diesel comprado direto para o equipamento entra no diesel dele (litros e valor), não na manutenção.
- Transação do cartão combustível pode ser lançada no apontamento do equipamento, com o serviço, e passa a contar no consumo.
- Consumo planejado (L/h) por equipamento ao lado do real e do padrão.

**Projeção editável (lote 15)**
- Cópia do planejamento dentro da projeção: o engenheiro atualiza a produção por dia (com a média real ao lado), preços, quantidades e coeficientes dos recursos, inclui ou retira serviços e recursos; o planejamento aprovado não muda.
- O custo do saldo passa a ser calculado por essa cópia; a projeção seguinte parte da cópia já ajustada.
- Registro do que a projeção mudou em relação ao planejamento aprovado.
- Percentual de custo por mês separado do de faturamento, por item.

**Regras gerais (lote 16)**
- O diretor inclui, altera ou exclui produção, apontamento de equipamento e lançamento de custo em mês fechado, sem reabrir o mês, com justificativa obrigatória gravada na auditoria.
- Exclusão com motivo também em itens do contrato, alojamentos, reposições de caixa, movimentos financeiros, transações do cartão, contratos de terceiros em rascunho e taxas de entrega.
- Relatório de impostos retidos por NF de medição, na aba de apoio da contabilidade, com exportação.

**Pessoal e folha (lote 17)**
- Quadro de funções previsto × pago: pessoas, salário e adicionais, horas extras, encargos e total (diretor e DP).
- Comparativo por colaborador no período de ponto: serviço, dias trabalhados, faltas, horas extras a 50% e a 100% e acima do limite, sem valores em reais.
- Horas extras previstas no plano × realizadas, mês a mês.
- Enquanto a folha do mês não fecha, o fechamento mostra a estimativa do custo de pessoal (salários, horas extras do ponto e leis sociais do plano).

**Cadastros e alçadas pendentes (lote 18)**
- DP marca a documentação da admissão como conferida; setor nas equipes.
- ADM consulta os custos da obra (sem a folha), cadastra alojamentos e escolhe o alojamento do colaborador.
- Financeiro só lança título avulso de guia, reposição de caixa ou adiantamento.
- Quantidade da produção calculada também pelos quilômetros.

**Carga de colaboradores e comparações de produção (lote 19)**
- Carga inicial de colaboradores por planilha, com validação linha a linha; ou entra tudo, ou nada.
- Taxa do contrato ao lado da taxa do plano e da de campo; distância média real de transporte × distância licitada.

**Folha e ponto configuráveis, vigências, arredondamento, rateio e frete (lote 20)**
- Percentual da hora extra por tipo de dia e horário padrão por dia da semana.
- Incidências das rubricas usadas no cálculo; com os valores iniciais, a folha dá o mesmo resultado de antes.
- Parâmetros com vigência; arredondamento na gravação.
- Nota de alimentação rateada pelos serviços; rotas de frete e frete esperado pela distância.

**Fotos do checklist para o dono (lote 21)**
- Função no servidor (`supabase/functions/chk-fotos`) que, a partir do link de validação, devolve links temporários das fotos; botão "Ver as fotos" na página pública.
- Publicada sem login porque a página do dono não tem login: a chave de acesso é o próprio link do checklist.

**Pontos atendidos em parte (lote 22, migração 0096)**
- Fichas: faixa por ticket, estaca de origem por viagem e horários das viagens no BGS.
- Acerto de diesel com o locador calculado (capacidade do tanque no cadastro; preço médio das compras).
- Ponto: transferido continua na lista da obra de origem; cada dia só na obra em que o colaborador estava; configuração com vigência.
- Lista de alimentação do escritório separada.
- Lançamentos de origem abertos a partir do RD por grupo, quadro anual, RD do ano, resultado da obra, lançamentos e razão contábeis.
- Comparação entre versões da projeção recurso a recurso.
- Exclusão com motivo em mais 22 tabelas.
- Correção: a aba Equipes (Colaboradores) dava erro ao abrir desde o lote de cadastros; corrigida.
- Conferido no navegador local: as janelas de origem (cinco relatórios) e o pedido de motivo. Só por teste de banco e compilação: transferido no ponto, vigência, acerto de diesel, lista do escritório, campos novos das fichas e a tela da comparação da projeção.

**Terceira auditoria, lote 23 (migrações 0097 e 0098): equipamentos e pessoal**

A terceira auditoria releu as 1.084 linhas com cinco leitores independentes e apontou 45 lacunas. Este lote fecha as de equipamentos (12) e a maior parte das de pessoal (13 de 14).

- Equipamentos: locação mensal de alugado não desconta mais a proporção duas vezes; diária em dois serviços no mesmo dia vale uma diária, dividida pelas horas; sem checklist de entrada o equipamento não entra na medição; a obra do equipamento só muda pela movimentação; abastecimento por tanque ou comboio exige o tanque; salto de odômetro com limite por obra; envio do checklist registrado e resposta recusada depois do prazo; e-mail da sede para equipamento próprio; prazo de resposta e salto de odômetro no cadastro da obra; serviço e R$/litro nas transações do cartão; quadro de medição pelo período da obra e com o custo fechado; saldo de estoque somado no banco.
- Pessoal: nota de alimentação só é aprovada vinculada ao período; a nota em rascunho aparece para vincular e ratear; rateio por centro de custo de alimentação, sem tocar nos outros itens; mapa de marmitas do mês por fornecedor; premiação com rubrica e incidências próprias; DGP com centro de custo do componente e hora extra pelo percentual da obra; taxa de entrega autorizada pelo ADM; recibo do eSocial obrigatório na admissão; "sem hora extra" pela equipe do dia; horas acima do limite por colaborador mês a mês e por equipe no intervalo; holerite com premiação e descontos discriminados; lista de alimentação com assinatura por refeição.
- Não feito neste lote: no DGP avulso de hora extra, a base ainda não inclui insalubridade/periculosidade nem DSR (a forma "na próxima folha" calcula como a folha); o serviço do DGP é o do cadastro atual.
- Conferência: 69 roteiros de banco passando e funções de produção iguais às testadas. As telas deste lote foram só compiladas, não abertas no navegador.

**Terceira auditoria, lote 24 (migração 0099): planejamento, produção, gestão e anexos**

- Planejamento: diesel e lubrificante gerados nos centros de custo próprios (CC0035 e CC0037; no indireto, CC0005); linha de equipamento com garantia de horas custa o maior entre as horas previstas e a garantia; quadro por item com o preço reajustado e com deságio (o mesmo do faturamento do plano) e o custo unitário aberto por natureza.
- Produção: a conferência e o mês previsto de medição são do engenheiro ou do diretor, com nome e hora; a produção criada pela conferência da ficha pelo controller nasce sem a conferência do engenheiro; resumo do mês por serviço e frente com a eficiência; levantamentos e cubações anexados com fonte e versão.
- Fichas: reparo com a área da revisão de projeto e o reflexo em reais; reciclagem com a taxa de cimento de projeto e alerta; usina com a distância para o momento de transporte da massa.
- Carreteiros: composição do preço (locação, operador, diesel) no cadastro; tickets da usina com caminhão de terceiro entram no resumo em t·km.
- Fechamento: o mês só fecha depois da folha fechada e da medição aprovada, ou com ressalva justificada, que fica gravada; preço planejado × praticado também para terceiros, pelo item do contrato.
- Projeção: produção média dos últimos 3 meses ao lado da do ano; última referência e média recente de preço ao lado de cada recurso; lucratividade % acumulada mês a mês e a do planejado.
- Resultado da obra: margem planejada e realizada por mês e os acumulados de faturamento, custo, resultado e margem.
- Correção: a aba "Medição e consumo do mês" de Equipamentos quebrou ao abrir entre o lote 23 e este (faltava uma importação); encontrada no teste de navegador e corrigida.
- Conferência: 69 roteiros de banco passando; funções de produção iguais às testadas; todas as telas alteradas nos lotes 23 e 24 abertas no navegador local sem erro (20 telas e abas). Não foram exercitados cliques de gravação nas telas novas, e o site publicado não foi aberto.
- Ficou de fora, de propósito: lista de alimentação separada por fornecedor (hoje sai por equipe, com assinatura por refeição); viagens de massa no relatório detalhado de viagens (entram só no resumo); base do DGP avulso com insalubridade e DSR.

**Terceira auditoria, lote 25 (migração 0100): os quatro pontos que tinham ficado em parte**

- Lista de alimentação: uma por fornecedor, só com as refeições que ele fornece; conferida no navegador local com dois fornecedores fictícios (padaria com café e lanche, restaurante com almoço e jantar).
- Marmitas divergentes do ponto seguram a aprovação da nota do período.
- DGP de hora extra com a base e o DSR da folha: 2 h a 50% sobre R$ 2.200 passam de R$ 30,00 para R$ 34,44 (DSR de 4 descansos em 27 dias úteis). DGP já programado não é recalculado.
- Transporte de massa no relatório de viagens, por faixa.
- Conferência: 69 roteiros de banco passando; funções de produção iguais às testadas. A tela do relatório de viagens foi só compilada.

**Lote 26 (migrações 0101 a 0103): definições do cliente como regras configuráveis**

As definições que aguardavam a DAS foram implantadas como opções, cada uma com o padrão igual ao comportamento de antes. Nada muda até o diretor alterar a regra na tela “Regras da empresa” (menu Sistema) ou no cadastro indicado; toda alteração fica na auditoria.

- Tela “Regras da empresa”: 18 regras, com valor geral e, quando faz sentido, valor próprio da obra.
- Acesso: segunda etapa obrigatória por perfil (imposta no banco), diretor no nível do engenheiro, usuário ligado ao funcionário, controller com pessoal, “não se aplica” na admissão.
- Operação: topografia (sem controle, aviso ou bloqueio) com registro das liberações, custo desde o lançamento, nota de mês fechado, projetado do RD, alerta de hora extra por produção, parada mecânica por equipamento, banco de horas por dia da semana, noturno por equipe, tipos de dia e refeições.
- Impostos e contabilidade: modo do ISS, alíquota própria da obra, layout do arquivo do contador, empresas e CNPJs.
- Ferramentas novas: simulação de reequilíbrio, negociações de preço, cronograma do plano, ficha de cubação por estaca, envio automático de e-mail (aguarda a contratação do serviço).
- Conferência: 70 roteiros de banco passando (um novo, só das regras); funções de produção iguais às testadas; telas abertas no navegador local como diretor e como controller, com duas regras gravadas pela tela. Não exercitados: a segunda etapa obrigatória com login real, o envio de e-mail (sem serviço contratado) e os efeitos de cada regra na tela (só no banco).
- Limites: a regra do banco de 3,5 h é uma forma geral, a confirmar; “projetado pela projeção” vale no RD do mês, não no do ano; os CNPJs são cadastro e vínculo, sem separar relatórios; o desconto por parada usa 8 h por dia e 220 h por mês para locação diária e mensal.

**Lote 27 (migração 0104): contabilidade por CNPJ**

- Balancete, razão e lançamentos por empresa do grupo: as obras que cada CNPJ fatura; a empresa principal reúne as obras sem CNPJ próprio e os lançamentos sem obra. O financeiro continua por obra ou consolidado.
- Correção de informação: o "projetado pela projeção" já valia também no RD do ano, que é montado mês a mês pela mesma função; o texto da regra e dos documentos foi corrigido.
- Conferência: teste de banco novo no roteiro contábil (70 roteiros passando) e tela aberta no navegador local com um consórcio fictício.

**Lote 28 (migração 0105): financeiro por CNPJ**

- Contas a pagar e a receber, fluxo de caixa e bancos por empresa do grupo: os títulos das obras que o CNPJ fatura e as contas bancárias da empresa (campo novo no cadastro da conta). A empresa principal fica com os títulos sem obra, as obras sem CNPJ próprio e as contas sem empresa.
- O caixa da obra continua por obra.
- Conferência: teste de banco novo no roteiro financeiro (a soma por empresa fecha com o consolidado; 70 roteiros passando) e tela aberta no navegador local com um consórcio fictício, sem erro. Baixa, programação e remessa com a empresa selecionada não foram exercitadas.

**Lote 29 (migração 0106): negociações com aprovação e aplicação; DGP no serviço do mês do erro**

- Negociação de preço: o engenheiro aplica o preço negociado a um recurso do planejamento ou da projeção em rascunho; a negociação guarda onde foi aplicada e o preço anterior, e não pode ser aplicada duas vezes. Regra nova: exigir a aprovação do diretor antes de aplicar (padrão: não exige). Plano aprovado continua congelado.
- DGP: o custo do mês de referência vai para o serviço em que o colaborador mais trabalhou naquele mês, pelo ponto; sem ponto, o do cadastro.
- Conferência: testes de banco novos (70 roteiros passando) e funções de produção iguais às testadas. No navegador local, de ponta a ponta: registrar e aplicar uma negociação (o preço do recurso mudou de R$ 100 para R$ 85) e a regra que impede o diretor de aprovar o nível do engenheiro numa compra (o sistema recusou com a mensagem da regra).

**Lote 30 (migração 0107): correções de uma revisão independente dos lotes 23 a 29**

Uma revisão independente do código dos últimos lotes encontrou 11 defeitos, todos corrigidos:

- **Fechamento:** a checagem da folha usava um valor de situação que não existe; com a folha fechada, o mês só fecharia "com ressalva". Corrigido; a ressalva antiga também deixa de ficar no mês fechado de novo.
- **Segunda etapa obrigatória:** sem o código, o perfil virava pendente, mas o acesso pela obra continuava aberto em algumas consultas (horas extras, pendências do ponto). Agora o acesso pela obra também fecha.
- **Horas acima do limite:** as consultas por equipe e por colaborador passavam para qualquer perfil com a obra; restritas a diretor, DP, ADM, engenheiro e controller.
- **Projetado pela projeção:** a administração central e os impostos eram somados duas vezes, e meses sem custo na projeção ficavam quase vazios. Agora valem os da projeção, uma vez só, e mês sem projeção segue pelo planejamento.
- **Garantia de horas:** entrava no custo do plano e sumia na cópia dentro da projeção; a cópia passou a levar a garantia.
- **Prazo do checklist:** contava da finalização mesmo sem o link ter sido enviado; passa a contar do primeiro envio registrado.
- **Desconto por parada mecânica:** não era refeito ao gerar a medição de novo.
- **Diária dividida entre serviços:** os centavos não fechavam com dias × diária; a maior parcela fecha o total.
- **Carreteiro por diária** com terra e massa no mesmo dia recebia duas diárias; agora é uma linha só.
- **Saldo dos bancos** mudava com o filtro de obra ou de empresa; passa a usar todos os títulos pagos na conta.

Também neste lote: erros de integridade do banco que chegavam em inglês viram frases em português, e o quadro de liberações da topografia continua visível enquanto houver liberações, mesmo com a regra desligada.

Conferência: 70 roteiros de banco passando, com testes novos para os três defeitos mais sérios; funções de produção iguais às testadas. As telas alteradas foram só compiladas. Nenhum desses defeitos tinha efeito nos dados de demonstração (não há folha fechada, regra alterada nem carreteiro por diária em produção).

**Lote 31 (migração 0108): preparação para o primeiro uso real**

- **Site publicado aberto pela primeira vez num navegador:** carregou em cerca de 2 segundos, mostra a tela de entrada, responde "E-mail ou senha incorretos" a credencial errada, e a página pública do checklist abre com o link real e recusa link inexistente. Não foi possível entrar (não tenho credenciais), então as telas internas do site publicado seguem sem conferência direta.
- **Varredura local completa:** as 26 telas e todas as abas, com os sete perfis: 390 verificações, nenhum erro.
- **Avisos do banco de produção:** quatro funções sem caminho de busca fixo, corrigidas; cinco regras de acesso que reavaliavam o usuário a cada linha, corrigidas; 149 índices criados nas chaves estrangeiras. Continuam, por desenho, as duas funções públicas da página do dono. Fica para a DAS ligar no painel a proteção contra senha vazada.
- **Guia de primeiro uso** (`guia-primeiro-uso.md` e PDF): decisões de infraestrutura, contas, ordem dos cadastros, rotina do primeiro mês, conferências e o que fazer com a obra de demonstração.
- **Ponto de atenção:** a conta do banco de dados está no plano gratuito, que pode pausar o projeto sem uso e não garante cópia de segurança automática. Para uso real, é preciso plano pago. (Superado no lote 34: o backup diário externo dispensa o plano pago; continuam valendo os limites do plano gratuito.)
- Um teste de aceite dependia da data do dia (gerava ponto "até hoje") e foi tornado estável. Os roteiros usam datas de dezembro de 2026 e podem precisar de ajuste quando o período virar.

**Lote 32: site publicado conferido com login real**

- Criadas três contas de demonstração (engenheiro, controller e ADM de equipamentos), só com acesso à obra `DEMO-001`. As senhas foram entregues fora do repositório. A conta que estava pendente foi liberada como engenheiro, só na obra de demonstração.
- **Site publicado, com as três contas:** entrada, menu de cada perfil, as 26 telas e todas as abas, botão Segurança e saída: 150 verificações, nenhuma falha. Os números do painel publicado conferem com o roteiro.
- **Fotos na página do dono, de ponta a ponta:** uma imagem de teste foi enviada pela conta de campo, a função devolveu o link temporário, o arquivo baixado é idêntico ao enviado e a miniatura abriu na página pública. O registro da foto foi retirado em seguida; o arquivo de teste (202 bytes) ficou no armazenamento, sem vínculo, porque o perfil de campo não exclui arquivos e o serviço não permite a exclusão direta. Pode ser apagado pelo painel.
- Não conferido com login real: o perfil de diretor (não tenho a senha), e portanto as ações só dele (reabrir mês, regras, usuários) no site publicado; estas foram ensaiadas no ambiente local.

**Lote 33: quarta revisão independente, frente por frente (migrações 0109 a 0114)**

Seis revisores independentes, um por grupo de frentes, leram o código e reproduziram cada defeito no banco de teste antes de relatar. Foram 97 defeitos confirmados (12 de gravidade alta); 94 distintos, todos corrigidos, cada frente com seu teste de aceite novo.

- **Financeiro, contábil e impostos (16):** estorno de parcial com título quitado; boleto, dinheiro e débito fora do arquivo de pagamento; título não entra em dois arquivos sem "reenviar"; valor da baixa tem de fechar com o título; contábil por CNPJ para o que não tem obra; depreciação e competência na conciliação gerencial × contábil; título avulso pago não é alterado; retenções não passam do valor da NF; material aplicado na base do ISS; prazo médio por cliente e obra.
- **Acesso e segurança (9):** custo de terceiro não vira conta a pagar trocando a origem; engenheiro não lê mais folha e salários pela auditoria; acesso ao pessoal depende do perfil, não só do vínculo com a obra; perfis de campo não leem os números do fechamento; edição de código de cadastro; data local; busca no servidor em listas grandes; "Esqueci a senha" e "Trocar senha".
- **Planejamento, produção e medições (15 + 2):** sugestão da medição respeita competência e "executado e não medido"; faturamento do plano com o mesmo arredondamento da medição; unidade da ficha conferida com a do item; estaca decrescente; regra nova para medição acima do saldo; produção vinda de ficha protegida; distribuição mensal fecha em 100%; reequilíbrio com deságio; topografia avisa de fato e a ficha gera a liberação; exportação para Excel de campos numéricos e células mescladas.
- **Equipamentos, diesel e compras (17 + 1):** conta a pagar de locação só com medição aprovada; custo de locação aprovado não é editado à mão; rascunho de compra não entra em mês fechado; locação mensal sem dia em dobro; desconto de parada só por manutenção; conferência do cartão sem o diesel do tanque; datas no fuso de Brasília; valor do alugado só pelo diretor; painel de checklists sem limite de 500.
- **Pessoal, ponto e folha (21 + 1):** ADM não altera salário nem dados bancários depois do envio ao DP; folha usa a configuração do fim do período de ponto; engenheiro e financeiro abrem o anexo do DGP; dia de período travado não muda de período; lançamento gerado por DGP protegido; DGP de desligado, de desconto e de reembolso tratados; férias com saldo em dias; trava de alimentação soma notas do mesmo fornecedor; paginação das listas; ponto só é enviado no fim do período (regra nova libera); recibo do eSocial no desligamento.
- **Fechamento, resultado e projeção (16):** rascunho de projeção recebe o mês fechado depois; RD do mês, pendências e RD por grupo pela mesma conta do RD do ano; custo planejado com adm. central e impostos; nova projeção herda os ajustes da anterior; mês fechado guarda as taxas usadas; controller não altera a projeção; exportação do RD; mês futuro não fecha.
- **Regras novas em "Regras da empresa":** medição do cliente acima do saldo (avisa ou bloqueia) e envio antecipado do ponto.
- **Conferência:** banco de teste recriado com as seis migrações na ordem; 76 testes de aceite, nenhuma falha; 375 verificações de tela com sete perfis, nenhuma falha depois de corrigida uma quebra na tela de Alimentação; as 262 funções de produção idênticas às do banco de teste, nenhuma tabela sem RLS, e só as duas funções da página pública abertas a quem não entrou.
- **Não conferido:** as correções de tela foram verificadas por abertura das telas, não por execução de cada fluxo no navegador; recuperação de senha por e-mail depende da configuração do serviço de autenticação e não foi testada.
- **Ficou para decisão da empresa:** quem pode alterar banco e PIX de fornecedor (hoje controller, ADM e ADM de equipamentos também alteram, com registro na auditoria); o primeiro cadastro vira diretor quando não existe nenhum diretor.

**Lote 34: pontos menores da revisão 4 e backup externo (migrações 0115 e 0116)**

- **Linhas protegidas:** em "Outros custos" e nos lançamentos complementares do ponto, a linha que o sistema gerou (medição de equipamentos, folha, DGP, adiantamento) mostra "protegido" no lugar de Editar e Excluir.
- **Checklist de saída:** ao finalizar, o sistema oferece registrar a saída do equipamento para o pátio com a data e a leitura do checklist; a frota avisa quando há checklist de saída finalizado e o equipamento continua alocado.
- **Inventário e saída com data passada:** a conta usa o saldo daquela data; saída retroativa não pode deixar o saldo de hoje negativo; data futura é recusada.
- **Regra do custo da compra desde o lançamento:** não muda enquanto houver compra em rascunho em mês fechado nas obras atingidas.
- **Projeção:** mês reaberto volta a ser projetado no rascunho e recebe o realizado de novo ao fechar.
- **Listas grandes:** as consultas que podiam passar de 1.000 linhas (financeiro, contábil, custos, produção, estoque, apontamentos, checklists, contrato, planejamento, projeção, RD) passaram a ler tudo em páginas.
- **Financeiro:** botão "Fatura do locador" nos títulos de locação.
- **Backup externo:** cópia diária de todas as tabelas, dos logins e dos anexos para um armazenamento privado na Vercel, sem plano pago do Supabase; painel do diretor em "Usuários e acessos"; roteiro de restauração. Detalhes e limites em `docs/backup-e-restauracao.md`.
- **Backup no computador do diretor (migração 0117):** pasta do computador vinculada ao navegador, cópia de dados e anexos com um clique ou sozinha ao abrir o sistema, conferência da cópia e registro no histórico; em navegador sem acesso a pastas, arquivo .zip só com os dados.
- **Conferência:** 78 testes de aceite; 390 verificações de tela com sete perfis, nenhuma falha; backup real executado em produção e lido de volta; restauração conferida no banco de teste.
- **Não conferido:** a produção lançada por ficha conferida continua mostrando "Editar" (o banco recusa a alteração dos campos protegidos); o botão da fatura do locador não foi exercitado com um título real de locação; download do backup e restauração num projeto Supabase de verdade.

## O que segue em aberto

A lista atual do que falta e do que depende de definição da DAS, por módulo, está em `comparativo-especificacao.md`.
