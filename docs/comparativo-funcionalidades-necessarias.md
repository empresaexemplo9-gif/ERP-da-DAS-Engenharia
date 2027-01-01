# Comparativo: "ERP DAS: funcionalidades necessárias" × plataforma EAR

Documento do cliente: levantamento de 19/12/2026 (14 seções). Comparação feita por leitura do código e das migrações em 22/12/2026. Em 24/12/2026 a comparação foi refeita pelo uso das telas, com o sistema vazio, como cada setor vai usar; o resultado está na seção "Verificação pelas telas a partir do sistema vazio", no fim deste documento.

Legenda: **Atende** = a plataforma já faz o que o item pede. **Parcial** = existe algo próximo e falta uma parte. **Falta** = não existe. A coluna "Situação" é atualizada a cada entrega; "Entregue" indica o lote em que o item foi concluído.

Os materiais da seção 14 (fichas em branco, planilha de fechamento e avanço físico) foram usados só como modelo de campos e de cálculo. Nenhum dado real dessas planilhas foi carregado na plataforma.

## 1. Cadastros

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 1.1 | Obra, rodovia | Atende | |
| 1.1 | Estaca inicial e final da obra | Falta | Campos na obra |
| 1.1 | Trechos da obra | Falta | Cadastro de trechos com estacas |
| 1.1 | Estaca = 20 m | Atende | Passa a ser parâmetro da obra |
| 1.1 | Opção de trabalhar por km ou extensão | Parcial | Preferência por obra |
| 1.2 | Equipamentos próprios e de terceiros, prefixo, placa, proprietário, situação | Atende | |
| 1.2 | Datas de entrada e saída | Parcial | Campos no cadastro |
| 1.2 | Desativado não aceita lançamentos | Parcial | Trava no banco (hoje só a tela filtra) |
| 1.3 | Colaboradores e equipes, operador vinculado, integração com o DP | Atende | |
| 1.4 | Contrato com número, objeto, vigência, situação | Parcial | Número no contrato de terceiro e na locação |
| 1.4 | Documento do contrato anexado | Falta | Anexo no contrato |
| 1.4 | Forma de pagamento: mensal, diária, transporte ou produção | Parcial | Campo único no contrato; mensal no contrato de terceiro |
| 1.5 | Serviços (lista inicial) | Atende | |
| 1.5 | Período previsto de cada serviço | Parcial | Datas por obra |
| 1.5 | Materiais usados por serviço | Parcial | Vínculo serviço × material |
| 1.6 | Fornecedores e materiais com unidade | Atende | |
| 1.6 | Preço por fornecedor e material | Parcial | Preço vigente com data |
| 1.6 | Distância do fornecedor até o trecho | Parcial | Distância e estaca de acesso |
| 1.7 | Depósitos: usina, jazida, tanque | Atende | |
| 1.7 | Depósito tipo caixa de empréstimo | Falta | O tipo |
| 1.7 | Estaca e afastamento da rodovia | Falta | Campos e uso na distância |
| 1.7 | Usina com traço e densidade da massa | Parcial | Traço e densidade por usina |
| 1.8 | Cubagem com medidas da caçamba | Falta | Medidas e cálculo |
| 1.8 | Nova cubagem vale a partir do recadastro | Falta | Histórico por data |

## 2. Apontamento de equipamentos

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 2.1 | Lançamento diário por equipamento, frente, horas com leitura inicial e final | Atende | |
| 2.1 | Operador | Parcial | Sugerir o operador habitual |
| 2.1 | Quilômetros como quantidade do dia | Parcial | Km rodado e preço por km |
| 2.2 | Horas de manutenção mecânica com descrição da ocorrência | Parcial | Campo próprio e descrição no apontamento |
| 2.3 | Motivo do dia sem trabalho | Parcial | Obrigatório em dia sem hora |
| 2.3 | À disposição da obra × do proprietário, com efeito no pagamento | Falta | Classificação e efeito |
| 2.4 | Folga de pagamento por período | Falta | Tudo |
| 2.4 | Alerta perto de 60 dias de trabalho | Falta | Tudo |
| 2.5 | Valor do dia calculado pelo contrato | Parcial | Valor por dia (hoje só o mês) |

## 3. Materiais, estoque e transporte

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 3.1 | Entrada por nota com leitura automática (XML) | Atende | |
| 3.1 | Entrada por ticket, sem nota | Falta | Entrada por ticket que depois se junta à nota |
| 3.2 | Fornecedor, material, quantidade, depósito, serviço | Atende | |
| 3.2 | Caminhão na entrada | Falta | Placa |
| 3.3 | Transporte do fornecedor × contratado pela obra | Falta | Opção na entrada e efeito no frete |
| 3.4 | Transferência entre depósitos | Atende | |
| 3.4 | Usina móvel | Parcial | Marca de móvel e mudança de local |
| 3.5 | Estoque por entradas e consumo | Parcial | Aviso quando a produção não baixa material |
| 3.5 | Consumo previsto × comprado | Parcial | Quadro direto |
| 3.6 | Distância e valor de cada viagem | Parcial | Por viagem, com as três parcelas |

## 4. Produção diária

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 4.1 | Terraplenagem: estaca de descarga e nº de viagens | Atende | |
| 4.1 | Equipamento de carga, caminhão, material e origem ligados aos cadastros | Parcial | Vínculo com frota, insumo e depósito |
| 4.2 | CBUQ: caminhão, ticket, toneladas, estacas, largura | Atende | |
| 4.2 | CBUQ: usina e lado da pista | Falta | Campos na ficha |
| 4.2 | Viagem dividida em mais de um ponto | Parcial | Conferência de que a soma fecha com o ticket |
| 4.3 | Pintura de ligação junto com o asfalto, taxa do laboratório | Falta | Lançamento junto; quantidade = área × taxa |
| 4.4 | Demais serviços no mesmo modelo | Parcial | Fichas do cliente (ver anexo abaixo) |
| 4.5 | Aviso de diferença de quantidade ou espessura | Parcial | Aviso por linha e em toneladas |
| 4 | Trecho (estacas, lado) da ficha chega à produção | Falta | Hoje a ficha grava só o total |

## 5. Cálculos automáticos

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 5.1 | Distância = fornecedor até o trecho + estacas × 20 m + afastamento | Parcial | Soma das três parcelas |
| 5.2 | Valor da viagem = quantidade × distância × preço | Parcial | Valor por viagem; preço do contrato |
| 5.3 | Pagamento por produção (recicladora) | Parcial | Volume em m³ da ficha; filtro por contrato e equipamento |
| 5.4 | Asfalto: área e espessura | Atende | |
| 5.4 | Asfalto: volume e toneladas teóricas | Parcial | Linhas de volume e tonelada prevista |
| 5.5 | Pintura = área × taxa | Parcial | Conta direta |
| 5.6 | Eficiência = executado ÷ planejado | Parcial | Planejado do dia |
| 5.7 | Medição = apurado + créditos − adiantamentos e descontos | Parcial | Créditos, adiantamentos e descontos em R$ |

## 6. Resumo diário de produção

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 6.1 | Montagem automática com o dia anterior, disponível até 8h | Falta | Tudo |
| 6.2 | Clima e condição de trabalho | Falta | Campos |
| 6.2 | Trecho, serviços, planejado, realizado, eficiência, acumulado | Parcial | Reunir no resumo |
| 6.3 | Ocorrências mecânicas e motivo do dia sem produção | Parcial | Reunir no resumo |
| 6.4 | Observações do controller e validação | Falta | Fluxo |
| 6.5 | Envio por e-mail a destinatários definidos | Falta | Envio e cadastro de destinatários |

## 7. Combustível

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 7.1 | Entrada, saída e saldo por tanque | Atende | |
| 7.2 | Abastecimento por equipamento, quantidade, km ou horas | Atende | |
| 7.2 | Placa no lançamento | Parcial | Mostrar a placa |
| 7.2 | Foto do abastecimento | Falta | Anexo |
| 7.3 | Consumo médio por equipamento | Atende | |
| 7.3 | Alerta fora do padrão, sem bloquear | Parcial | Aviso no lançamento |
| 7.4 | Histórico de preço, litros e valor por combustível | Parcial | Quadro por combustível com totais |

## 8. Requisições de compra

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 8.1 | Solicitação, aprovação e autorização de compra com valor exato | Falta | Tudo (a compra hoje nasce da nota) |
| 8.2 | Classificação: adiantamento, fornecimento sem desconto, manutenção preventiva, crédito | Falta | Tudo |
| 8.3 | Vínculo com contrato e equipamento; entra sozinha na medição | Falta | Tudo |
| 8.4 | Fechamento mensal por fornecedor | Falta | Tudo |

Entregue no lote 8 (tela "Requisições de compra"): os quatro itens passam a "Atende". Ver "Ordem de implantação".

## 9. Medição de terceiros

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 9.1 | Geração por contrato, equipamento e período | Parcial | Período livre; equipamento no contrato |
| 9.2 | Reunião automática de apontamentos, produção, transportes | Parcial | Automática e detalhada |
| 9.2 | Notas, abastecimentos, manutenções, requisições, créditos e descontos | Falta | Tudo |
| 9.3 | Documento com resumo e memória de cálculo | Falta | Documento |
| 9.4 | Assinatura digital das duas partes | Falta | Assinatura |
| 9.4 | Envio ao financeiro sem novo lançamento | Atende | |

Entregue no lote 9 (tela "Contratos de terceiros", aba "Medições do período", e página pública de assinatura): os seis itens passam a "Atende", com as ressalvas de "O que ficou de fora". Ver "Ordem de implantação".

## 10. Financeiro

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 10.1 | Contas a pagar de medições e compras sem redigitação | Atende | |
| 10.1 | Contas a pagar de requisições | Atende (lote 8) | O fechamento do fornecedor gera os títulos |
| 10.2 | Fornecedor, item e valor na mesma tela | Atende | |
| 10.2 | Dados bancários, mês de referência, centro de custo e observação na mesma tela | Parcial | Colunas no título |
| 10.3 | Nota, boleto e fotos a um clique | Parcial | Vários anexos por lançamento |
| 10.4 | Boleto × soma das ordens de compra | Falta | Tudo |
| 10.5 | Aprovação do engenheiro e liberação | Atende | |
| 10.5 | Conciliação bancária | Parcial | Um débito contra vários títulos |

Entregue no lote 10 (tela "Financeiro", abas "Contas a pagar" e "Bancos e conciliação"): os quatro itens pendentes passam a "Atende", com as ressalvas de "O que ficou de fora". Ver "Ordem de implantação".

## 11. Relatórios e painéis

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 11.1 | Produção por dia, mês, acumulado e saldo | Atende | |
| 11.1 | Últimos 7 dias | Falta | Visão de 7 dias |
| 11.2 | Média por dia trabalhado | Atende | |
| 11.2 | Média por dia corrido | Falta | Cálculo |
| 11.2 | Produtividade por equipamento e por caminhão | Parcial | Índices |
| 11.3 | Fechamento mensal por serviço: material, volume e espessura previstos × realizados | Parcial | Quadro único |
| 11.4 | Avanço físico por grupo de 25 estacas, etapa e excesso ou falta de material | Falta | Tudo |
| 11.5 | Filtros por obra e exportação | Atende | |
| 11.5 | Filtros por trecho, serviço e período; envio | Parcial | Filtros e envio |
| 11.6 | Visual resumido para apresentação | Parcial | Modo apresentação |

Entregue no lote 11 (tela nova "Relatórios e painéis", no grupo Gestão, para diretoria, engenharia e controller): todos os itens pendentes passam a "Atende", com as ressalvas de "O que ficou de fora". Ver "Ordem de implantação".

## 12. Acesso, controle e inteligência artificial

| Item | Exigência | Situação inicial | O que falta |
|---|---|---|---|
| 12.1 | Perfis diretoria, engenharia, controller, administrativo, financeiro | Atende | |
| 12.1 | Perfil apontador | Falta | Perfil |
| 12.2 | Só os materiais do serviço | Falta | Filtro (depende de 1.5) |
| 12.2 | Travas para cadastro incompleto | Parcial | Travas nos novos cadastros |
| 12.2 | Configurações restritas | Atende | |
| 12.3 | Leitura de fichas, notas e tickets por foto, com conferência humana | Falta | Leitura por IA |
| 12.4 | Divergências entre foto, lançamento e valor calculado | Parcial | Painel de divergências |

Entregue no lote 12: todos os itens pendentes passam a "Atende", com as ressalvas de "O que ficou de fora". A leitura por foto está pronta na plataforma e só entra em uso depois que a empresa cadastrar a chave do serviço de IA (ver "Ordem de implantação").

## 13. Etapas seguintes (o documento as trata como continuação)

| Item | Exigência | Situação inicial |
|---|---|---|
| 13.1 | Aplicativo de celular com lançamento sem internet | Falta |
| 13.2 | Integração com abastecimento | Parcial (importação do arquivo do cartão) |
| 13.2 | Integração com balança | Falta |
| 13.3 | Orçamento por centro de custo, previsto × gasto e projeção | Atende |

Entregue no lote 13: 13.1 e 13.2 passam a "Atende", com as ressalvas de "O que ficou de fora". O uso sem internet cobre fichas de campo, requisições de compra e abastecimentos; as integrações recebem os registros por um endereço próprio (com chave) ou por arquivo e passam por conferência antes de virar lançamento. As adaptações ao sistema específico de cada fornecedor de bomba e de balança dependem das informações da empresa. 13.3 não mudou: o documento diz que as regras serão detalhadas em reunião.

## Fichas de campo enviadas × fichas da plataforma

| Ficha do cliente | Ficha da plataforma | Diferença |
|---|---|---|
| Memória de serviço (bota-dentro e caminhão) | Viagens de caminhão | Falta ficha por escavadeira com horímetro, horário, origem e destino em estacas, afastamento, nº de viagens e classe (terraplenagem, pavimentação, drenagem, outros) |
| Produção de CBUQ (usina) | Usina: tickets | Falta transportador, quantidade e unidade |
| Acompanhamento de viagens de CBUQ | — | Falta (por motorista: saída, chegada, toneladas, temperatura, local de descarga) |
| Aplicação de CBUQ | Aplicação de CBUQ | Falta motorista, lado, km e espessura medida |
| Ticket de pesagem | Usina: tickets | Falta chegada no trecho e local de descarga |
| Fresagem | Fresagem | Falta lado/bordo/eixo, equipamento e operador |
| Reparo | Reparo profundo | Falta estacas e lado |
| Reciclagem | Reciclagem de base | Falta lado e cascalho em m³ |
| Imprimação | Imprimação e pintura | Atende |
| TSD | TSD / TSS | Falta fração de estaca, lado, taxas por linha e 3º banho |
| Pintura de ligação | Imprimação e pintura | Falta material e taxa por linha |
| Microrrevestimento | Microrrevestimento | Falta viagens por tamanho, conchas e camada |
| Monitoramento de viagens | — | Falta |
| Controle de pesagem | — | Falta |
| Saída de óleo de queima | — | Falta |
| Cubagem de caminhões | — | Falta (vai para o cadastro, item 1.8) |
| Recebimento de brita | — | Falta (entrada por ticket, item 3.1) |
| Retirada de areia | — | Falta |
| Controle de abastecimento (comboio) | Apontamento de diesel | Falta encerrante inicial e final |
| Viagens de BGS | BGS | Falta estaca da jazida, placa e material por viagem |

## Ordem de implantação

A implantação segue a ordem do documento: seção 1, depois 2, e assim por diante. Cada lote entregue é registrado abaixo.

| Lote | Conteúdo | Situação |
|---|---|---|
| 1 | Seção 1, cadastros: estacas e trechos da obra, comprimento da estaca por obra, datas de entrada e saída e trava de equipamento desativado, número, forma de pagamento, equipamento e documento no contrato, período e materiais por serviço, preço e distância por fornecedor e material, depósito com estaca e afastamento, usina com traço, densidade e mudança de local, cubagem medida com validade por data | Entregue em 22/12/2026 (migração 0118) |
| 2 | Seção 2, apontamento de equipamentos: operador e serviço sugeridos, quilômetros do dia e pagamento por km, horas de manutenção com descrição, dia sem trabalho com motivo e à disposição da obra ou do proprietário com efeito na diária, no mensal e na garantia, folga de pagamento por período, alerta do ciclo de 60 dias, valor do dia | Entregue em 22/12/2026 (migração 0119) |
| 3 | Seção 3, materiais, estoque e transporte: entrada por ticket com junção posterior à nota e conferência nota × tickets, caminhão e transporte (do fornecedor ou contratado pela obra) no ticket e na nota, distância em três parcelas e valor de cada viagem, frete das entradas por transportador, consumo previsto × comprado, aviso de produção sem baixa de material, foto do ticket | Entregue em 22/12/2026 (migração 0120) |
| 4 | Seção 4, produção diária: usina de origem, lado, motorista e espessura medida na aplicação de CBUQ, conferência da viagem dividida com o ticket da usina, pintura de ligação lançada junto (área × taxa do laboratório), aviso por linha e em toneladas, trecho de cada linha gravado na produção, origem e equipamento de carga ligados aos cadastros, cubagem na data da ficha, veículo inativo recusado, filtro dos materiais do serviço, campos das fichas do cliente e seis fichas novas (bota-dentro por escavadeira, viagens de CBUQ, monitoramento de viagens, pesagem, óleo de queima, retirada de areia) | Entregue em 23/12/2026 (migração 0121) |
| 5 | Seção 5, cálculos automáticos: valor de cada viagem na ficha (quantidade × distância × preço) com o preço do contrato aprovado do transportador valendo sobre o cadastro, DT mínimo por viagem, pagamento por produção em m³ (largura × espessura × extensão) filtrado pelo equipamento do contrato, frete das entradas por ticket na sugestão da medição, volume aplicado e previsto na aplicação de asfalto, programação do dia e eficiência = executado ÷ planejado, medição do terceiro = apurado − retenções + créditos − adiantamentos − descontos, com regra para o desconto abater ou não o custo | Entregue em 23/12/2026 (migração 0122) |
| 6 | Seção 6, resumo diário de produção: diário de obra (dia programado, condição, clima, chuva, efetivo, motivo de parada), resumo do dia montado sozinho (trecho, planejado, realizado, eficiência, acumulado no mês e na obra, horas, parada mecânica, combustível, ocorrências), observações e validação do controller com justificativa obrigatória do desvio, destinatários por obra, envio por e-mail com registro, quadro do mês com um dia por linha e aviso automático às 7h | Entregue em 23/12/2026 (migração 0123 e função resumo-email) |
| 7 | Seção 7, combustível: aba Abastecimentos com lançamento por equipamento e placa, litros, horímetro ou odômetro, encerrante da bomba, quem abasteceu e foto (câmera no celular); consumo sobre o uso desde o abastecimento anterior com alerta na hora e notificação, sem bloquear; conferência do encerrante; tanques com entradas, saídas e saldo do mês; consumo médio por equipamento; histórico de preço, litros e valor por combustível, com o preço a cada compra | Entregue em 23/12/2026 (migração 0124) |
| 8 | Seção 8, requisições de compra: tela "Requisições de compra" com solicitação pelo campo (ADM, apontador de equipamentos, controller), numeração R-0001 por obra, aprovação do engenheiro ou do diretor com aviso ao solicitante, autorização de compra impressa com fornecedor, item, valor exato, validade e assinaturas; classificação em adiantamento, fornecimento sem desconto, manutenção preventiva e crédito; vínculo com o terceiro pelo contrato ou pelo equipamento (o contrato único do equipamento vem sozinho); adiantamento abate e crédito soma na medição do terceiro sem redigitar (ao aprovar, ao abrir a medição e ao enviar), com opção de deixar para a medição seguinte; em equipamento alugado sem contrato, o desconto entra em "outros descontos" da medição de locação; atendimento com nota ou cupom e anexos; fechamento mensal por fornecedor com conferência, extrato para impressão e geração das contas a pagar (custo da obra já aprovado e título de adiantamento sem custo), com cancelamento; quatro regras da empresa (quem aprova, limite do engenheiro, manutenção em equipamento de terceiro, validade da autorização) | Entregue (migração 0125) |
| 9 | Seção 9, medição de terceiros: medição gerada por contrato ou por equipamento com período de fechamento livre (até três meses; a competência é o mês em que o custo entra); nasce com as quantidades reunidas dos apontamentos do equipamento (horas trabalhadas + à disposição da obra, diárias), das fichas de viagens, dos tickets e da produção do período, e com as requisições aprovadas; quadro "Reunido no período" com horas, paradas, disponibilidade mecânica, utilização, abastecimentos e manutenções, com desconto do diesel (litros × preço médio das compras) e da manutenção em um clique, uma vez só; documento "Resumo e memória de cálculo" para imprimir ou salvar em PDF, com código de verificação; assinatura eletrônica do terceiro por link (nome, CPF ou CNPJ com dígito verificador, data, hora e endereço de rede), com contestação, aviso ao controller e ao engenheiro e invalidação automática quando a medição muda; registro de quem conferiu, do engenheiro e do diretor; a assinatura pelo link vale como documento do terceiro para enviar à aprovação; vários anexos por medição (notas, boletins, fotos); lista única das medições do período com as de locação; crédito de requisição na medição de locação (pendência do lote 8) e correção do custo × conta a pagar da locação quando há adiantamento de requisição; quatro regras novas em "Regras da empresa" | Entregue (migração 0126) |
| 10 | Seção 10, financeiro: a lista de títulos mostra, na mesma tela, favorecido, dados bancários (PIX ou banco, agência e conta do cadastro), item, mês de referência, centro de custo, valor e observação (a da origem e a anotada pelo financeiro); nota, boleto, fotos e comprovante abrem com um clique logo abaixo da descrição, reunindo o que foi anexado na compra, na requisição, na medição do terceiro, na fatura do locador e no próprio financeiro (vários anexos por título, com tipo, quem anexou e motivo na remoção); "Detalhes" abre o título com os dados de um lado e os documentos do outro, os itens e as ordens de compra ou requisições (R-0001…) que o compõem; registro do boleto com valor, vencimento, número, arquivo e linha digitável (valor e vencimento lidos da linha de 47 dígitos, do código de barras ou da guia de 48), vinculado a um ou mais títulos do mesmo favorecido (o fechamento do fornecedor já vem com todos os seus títulos marcados) e conferido com a soma das ordens de compra: "confere", "maior" ou "menor", com alerta na lista, filtro "Boleto divergente", aceite da diferença com justificativa e programação dos títulos para o vencimento do boleto; o mesmo boleto não entra duas vezes e um título não fica em dois boletos; conciliação de um débito do extrato com vários títulos baixados (sugestão automática pelos títulos do mesmo boleto ou do mesmo favorecido no dia, conferência da soma, estorno travado enquanto conciliado); regras "Bloquear o pagamento de boleto que não fecha com as ordens de compra" e "Tolerância na conferência do boleto" | Entregue (migração 0127) |
| 11 | Seção 11, relatórios e painéis: tela "Relatórios e painéis" com filtros de período (hoje, 7 dias, mês, mês anterior, desde o início), serviço e trecho. Produção por serviço no dia, nos últimos 7 dias, no mês, no período e acumulada, com projeto, saldo a executar, média por dia corrido e por dia trabalhado, meta, eficiência e previsão de término comparada ao fim previsto; quadro dia a dia dos últimos 7 dias com a condição do diário. Indicadores do período (dias trabalhados e impraticáveis, disponibilidade mecânica, utilização, combustível, cargas na espessura, ensaios aprovados, próxima folga) e pendências a revisar. Custo direto por serviço com custo unitário e meta. Indicadores por equipamento em tabela única (horas, disponibilidade, utilização, consumo, produção por hora, valor contratado, custo de operação) e produtividade por caminhão (placa). Fechamento mensal por serviço em quadro único: volume, espessura e material previstos × realizados. Avanço físico por grupo de 25 estacas com percentual por serviço, etapa do grupo e destaque de excesso ou falta de material. Ensaios de qualidade com limite mínimo e máximo. Exportação para Excel, impressão ou PDF, envio por e-mail com resumo em texto e modo apresentação (poucos indicadores por tela, letras grandes). Regras novas: tamanho do grupo de estacas e tolerância de material | Entregue (migração 0128) |
| 12 | Seção 12, acesso, controle e inteligência artificial. **Perfil apontador**: entra só em "Fichas do apontador", cria e digita as fichas das obras a que está vinculado, anexa a foto e usa a leitura por foto; não confere, não lança na produção, não escolhe item do contrato e não altera ficha conferida. Recebe apenas os cadastros que a ficha precisa (obra, serviços, materiais, depósitos, placas e equipamentos, sem preços, valores de contrato nem dados de fornecedor); qualquer outro pedido do apontador é recusado no servidor, antes de chegar à tabela. Regra "Apontador vê só as fichas que ele mesmo criou". **Materiais do serviço**: em Compras, o serviço do item restringe a lista de insumos aos materiais ligados a ele, e o insumo restringe a lista de serviços; na Produção diária, "Material aplicado" mostra só os do serviço; sempre com "Mostrar todos" e sem restrição quando o serviço não tem material ligado. **Travas de cadastro incompleto** (regra ligada por padrão): fornecedor novo sem CNPJ ou CPF, trecho ativo sem estacas ou km, equipamento alugado sem locador e valor, e compra ou contrato de terceiro com fornecedor sem documento são recusados com a explicação do que falta; cadastros antigos continuam editáveis. Aba "Pendências" em Cadastros lista, por obra, o que precisa ser corrigido ou completado e onde. **Leitura por foto** (ficha de campo, nota, ticket de entrada e abastecimento): a foto ou o PDF vai para o serviço de IA, que devolve os campos; a tela mostra a imagem ao lado dos campos, destaca os lidos com dúvida, a pessoa corrige e só então os dados vão para o formulário, que ainda precisa ser salvo. Cada leitura fica registrada (quem, quando, o que foi lido, o que foi aceito, modelo e consumo) e na auditoria; limite diário por obra e chave liga/desliga nas Regras. **Divergências** (aba nova em Relatórios e painéis): foto × lançamento, campo a campo, separando o que foi ajustado na conferência da leitura do que mudou depois; e lançamento × calculado: espessura × projeto, quantidade × dimensões, horas × horímetro, horas do dia × jornada, litros × encerrante, aplicado × pesagem da usina e nota × tickets. Cada linha pode ser marcada como revisada, com nota e nome, e reaberta. Migração 0129, função `ler-foto` e teste `tests/aceite_secao12.sql`. | Entregue |
| 13 | Seção 13, etapas seguintes. **Lançamento em campo sem internet**: a plataforma passa a ser instalável no celular (ícone na tela inicial) e abre sem sinal depois do primeiro acesso com internet naquele aparelho. Tela "Campo sem internet": ficha de campo (apontador, controller, engenheiro, diretor), requisição de compra (ADM, ADM de equipamentos, controller, engenheiro, diretor) e abastecimento (ADM de equipamentos, engenheiro, diretor), com os cadastros da obra copiados para o aparelho. O que é digitado fica guardado no aparelho, com foto, e é enviado sozinho quando a conexão volta; reenviar não duplica. O que o sistema não aceitar (mês fechado, cadastro que deixou de existir, tanque não informado) volta com o motivo para corrigir e reenviar. Depois de enviado segue o caminho normal: conferência da ficha, aprovação da requisição, baixa do tanque. O sistema registra quem lançou, em qual aparelho, quando digitou e quando recebeu. **Integrações com bomba e balança**: tela "Integrações: bomba e balança" com caixa de entrada, importação de arquivo CSV e chaves de integração. O sistema da bomba ou da balança entrega os registros num endereço próprio, com chave criada pelo diretor ou engenheiro (mostrada uma única vez, revogável, guardada só como resumo); a tela traz as instruções para o fornecedor do sistema. Cada registro cai na caixa de entrada já casado com os cadastros (equipamento pelo código ou placa, tanque, fornecedor pelo CNPJ, material) e uma pessoa confere e lança: abastecimento vira lançamento do equipamento com baixa do tanque; pesagem de entrada vira entrada de material por ticket; pesagem de saída vira linha da ficha de usina do dia. Registro repetido não entra duas vezes; linha inválida é recusada com o motivo; mês fechado não recebe lançamento. Regras novas: "Lançar sozinho o que chega completo" (desligada por padrão) e "Limite de registros por dia, por chave" (padrão 5.000). Correção: três lançamentos sem data informada (movimento de estoque, mudança de equipamento de obra, adiantamento) usavam o dia do servidor e eram recusados como data futura entre 21h e meia-noite; passam a usar o dia no Brasil. | Migração `0130`, função `integracao`, aceite `tests/aceite_secao13.sql` |

### O que ficou de fora dos lotes 1 a 13

- Uso sem internet (lote 13): é a própria plataforma instalada pelo navegador do celular (aplicativo web), não um aplicativo publicado na loja da Apple ou do Google; a publicação em loja depende de contas de desenvolvedor da empresa. Cobre fichas de campo, requisições de compra e abastecimentos; as demais telas pedem internet.
- Uso sem internet: o aparelho precisa ter aberto a plataforma com internet ao menos uma vez (entrada feita e tela "Campo sem internet" aberta) para guardar os cadastros; cadastro criado depois só aparece após nova atualização com sinal. Os lançamentos ficam no armazenamento do navegador do aparelho: limpar os dados do navegador ou desinstalar o aplicativo antes de sincronizar apaga o que não foi enviado. Sair da conta não apaga: a saída avisa que os lançamentos continuam guardados e são enviados quando a mesma pessoa entrar de novo com internet. A leitura de foto por IA, a verificação de duplicidade e o saldo do tanque só funcionam com internet; sem sinal, essas conferências acontecem no envio.
- Uso sem internet: quem usa verificação em duas etapas consegue digitar sem sinal, mas o envio só acontece depois de confirmar o código, com internet. A sessão do aparelho expira se ficar muitos dias sem conexão; nesse caso é preciso entrar de novo, com sinal, para enviar.
- Integrações (lote 13): não foi informado qual sistema de bomba, de controle de frota e de balança a empresa usa. A entrega é um endereço genérico documentado (o fornecedor do sistema envia os registros) e a importação do arquivo exportado. Ler diretamente o equipamento (porta serial da balança, concentrador da bomba) ou buscar os dados no sistema do fornecedor depende do modelo e do acesso que a empresa fornecer. O extrato do cartão combustível continua na tela Equipamentos e diesel.
- Integrações: pesagem de saída entra na ficha de usina do dia sem motorista, faixa e temperatura quando o sistema da balança não os envia; o controller completa na conferência da ficha. Pesagem de entrada não calcula frete sozinha além do que a entrada por ticket já calcula.
- Orçamento, previsto × gasto e projeção (13.3): sem alteração neste lote; o documento informa que as regras serão detalhadas em reunião específica.

- Leitura por foto (lote 12): depende de a empresa contratar o serviço de IA e cadastrar a chave no painel do banco (segredo `ANTHROPIC_API_KEY` da função `ler-foto`); sem a chave, os botões explicam que a leitura não está ativada e a digitação segue normal. O serviço é cobrado por uso, direto da empresa. A leitura foi ensaiada com um serviço substituto (formato do pedido, respostas, recusas e erros); a leitura real de fichas manuscritas só pode ser avaliada com a chave e fichas reais da obra.
- Leitura por foto: lê uma foto ou um PDF por vez (PDF até 6 MB); ficha de várias páginas é lida página a página. Em nota e ticket, fornecedor e material só são escolhidos sozinhos quando o CNPJ ou o nome lido bate com o cadastro; serviço, centro de custo e depósito continuam sendo escolha de quem lança. Boleto continua fora (ver Financeiro).
- Perfil apontador (lote 12): trabalha só nas fichas. Não lança abastecimento, apontamento de equipamento nem diário; esses continuam com o ADM de equipamentos e o controller. O apontador lança fichas também sem internet pela tela "Campo sem internet" (lote 13).
- Filtro "só os materiais do serviço": vale nas fichas, em Compras e na Produção diária. Em requisições de compra e na entrada por ticket a lista continua completa, porque o material é escolhido antes do serviço.
- Travas de cadastro (lote 12): cobrem fornecedor, trecho, equipamento alugado, compra e contrato de terceiro. Os demais cadastros incompletos (equipamento sem consumo padrão, serviço sem espessura de projeto, depósito de origem sem estaca, veículo sem cubagem, ensaio sem limite) aparecem como pendência, sem bloquear.
- Divergências (lote 12): "horas do dia × jornada" só é conferida quando a regra "Jornada diária dos equipamentos" tem valor; a comparação foto × lançamento existe apenas para lançamentos que passaram pela leitura por foto.
- Saída de óleo de queima e retirada de areia são fichas de controle: ainda não baixam nem dão entrada no estoque sozinhas (use a requisição avulsa e a entrada por ticket).
- Encerrante inicial e final do comboio: entra com a seção 7.
- Créditos e adiantamentos das requisições aprovadas entram sozinhos na medição (lote 8). Abastecimentos e manutenções do equipamento do contrato aparecem na medição (lote 9) e viram desconto com um clique; o desconto automático do diesel é a regra "Descontar sozinho o diesel fornecido ao equipamento do terceiro". A manutenção não tem valor no apontamento: quem desconta informa o valor.
- O frete do ticket entra na medição do terceiro pela sugestão de quantidade (item do contrato com origem "entradas por ticket"); o preço usado é o do item do contrato.
- Financeiro (lote 10): o boleto é registrado pelo financeiro (valor digitado ou lido da linha digitável); não há leitura automática do PDF ou da foto do boleto, nem busca de boletos no banco (DDA), que depende de convênio bancário e fica com a homologação bancária. Dados bancários aparecem para fornecedores, terceiros, locadores e colaboradores (férias, 13º, rescisão e DGP); a folha mensal continua em um título só, sem dados individuais, e a guia avulsa não tem favorecido cadastrado. A conciliação de vários títulos exige que eles já estejam baixados na mesma conta do extrato.
- Medição de terceiros (lote 9): a assinatura é eletrônica simples, por link, com nome, CPF ou CNPJ, data, hora e endereço de rede; não é certificado ICP-Brasil nem plataforma de assinatura contratada. O link é enviado por cópia ou WhatsApp; o envio por e-mail depende do serviço de e-mail da empresa. As aprovações da empresa (controller, engenheiro e diretor) ficam registradas pelo login de cada um.
- Relatórios (lote 11): o envio monta o resumo em texto e abre o programa de e-mail com os destinatários do resumo diário; o Excel é baixado e anexado à mão. O envio pelo servidor, com anexo, depende do serviço de e-mail da empresa. Não há envio agendado.
- Relatórios: com trecho escolhido, entra só a produção lançada com estaca ou km, na proporção da extensão dentro do trecho; quantidade de projeto, saldo, previsão de término e eficiência valem para a obra inteira e ficam em branco, porque o contrato não traz quantidade por trecho.
- Relatórios: o avanço por estacas conta só lançamentos com estaca inicial e final; viagens e serviços lançados por km não entram. O previsto de material do grupo exige espessura ou taxa de projeto (na ficha ou no cadastro do serviço na obra); sem isso o grupo aparece sem comparação.
- Relatórios: a disponibilidade da tabela por equipamento considera só a parada mecânica (como na planilha modelo); dentro da medição do terceiro, todas as horas paradas continuam reduzindo a disponibilidade, conforme o contrato. O custo de operação por equipamento soma diesel, lubrificante e manutenção, sem a locação.
- Relatórios: o custo direto por serviço usa a origem do lançamento (compra, equipamento, folha, terceiro), não a divisão da planilha em equipamentos, transporte e materiais pelo traço.
- Ensaios de qualidade: lançados à mão, um resultado por linha, com limite por tipo; não há importação de laudo de laboratório nem cálculo de ensaio.
- Medição de locação (equipamento alugado sem contrato de terceiro) continua mensal, pela tela de Equipamentos; aparece na lista única do período, sem link de assinatura (vale a fatura do locador).
- Envio automático do resumo diário pelo servidor: depende de a empresa configurar o serviço de e-mail (chave e remetente). Até lá, o botão "Abrir no programa de e-mail" monta a mensagem pronta para os destinatários e registra o envio.
- O resumo não sai sozinho por e-mail às 8h: o documento pede a validação do controller antes do envio. Às 7h o sistema avisa o controller e a diretoria de que o resumo de ontem está montado.
- Combustível: a foto fica anexada ao abastecimento e pode ser lida (litros, medidor e encerrantes) para conferência, desde o lote 12. A ficha de abastecimento em branco para imprimir não entrou nas fichas do apontador.
- Combustível: abastecimento em posto sem o combustível informado aparece no histórico como "Combustível não informado"; o cartão combustível entra com o nome do produto que vier no extrato.

- Requisições: crédito a favor de equipamento alugado sem contrato de terceiro passou a entrar na medição de locação (lote 9), somando no valor a pagar e no custo.
- Requisições: o pagamento ao fornecedor nasce do fechamento mensal, em até dois títulos por fechamento (custo da obra e adiantamento por conta de terceiros). O confronto boleto × requisições é da seção 10.
- Requisições: o envio da autorização ao fornecedor é por impressão ou PDF; não há envio automático por e-mail ou WhatsApp.

### Definições a confirmar com o cliente

- Campo sem internet: confirmar quem lança o quê no celular (hoje: ficha pelo apontador e controller; requisição pelo ADM, ADM de equipamentos e controller; abastecimento pelo ADM de equipamentos; engenheiro e diretor, tudo) e se outros lançamentos devem funcionar sem sinal (apontamento diário de equipamento, checklist, diário de obra).
- Campo sem internet: confirmar se a empresa quer o aplicativo publicado nas lojas (exige contas de desenvolvedor Apple e Google em nome da empresa) ou se a instalação pelo navegador atende.
- Integrações: informar o sistema da bomba ou do controle de frota e o da balança (fabricante, modelo, como exporta ou envia os dados e o contato do suporte), para adaptar os campos e, se for o caso, buscar os dados direto no sistema.
- Integrações: confirmar se o que chega completo pode ser lançado sozinho (regra "Lançar sozinho o que chega completo", desligada por padrão) ou se sempre passa por uma pessoa; e quem confere (hoje: abastecimento pelo ADM de equipamentos, engenheiro e diretor; pesagem também pelo controller e pelo ADM).
- Integrações: confirmar se toda pesagem de saída da balança é massa da usina (vira linha da ficha de usina) e se a balança pesa em kg ou em toneladas (sem a unidade, o sistema considera kg acima de 500).

- Relatórios: quantidade de projeto do serviço. O sistema soma os itens do contrato (RPFO vigente) ligados ao serviço, na mesma unidade da produção; sem item, usa o planejamento do ano. Confirmar se o saldo a executar deve seguir o contrato ou o projeto executivo.
- Relatórios: previsão de término = fim do período + saldo ÷ média por dia corrido (como na planilha modelo). Confirmar se o cliente prefere a média por dia trabalhado.
- Relatórios: avanço por estacas. 100% = os dois lados da pista; LD ou LE valem metade, salvo largura da pista informada no cadastro do serviço. Confirmar a largura de projeto de cada camada e se o grupo é de 25 estacas em todas as obras (regra "Tamanho do grupo no avanço físico por estacas").
- Relatórios: excesso ou falta de material é destacado acima de 5% do previsto no grupo (regra "Tolerância de material no avanço por estacas"). Confirmar o percentual.
- Ensaios de qualidade: quais ensaios a empresa controla e os limites de projeto de cada um (o cadastro começa vazio).

- Financeiro: boleto que não fecha com as ordens de compra. O padrão só alerta e deixa o financeiro decidir; a regra "Bloquear o pagamento de boleto que não fecha com as ordens de compra" impede programar e pagar até a correção ou o aceite do diretor. Confirmar qual a empresa quer.
- Financeiro: tolerância da conferência do boleto. O padrão é zero (fecha no centavo); a regra "Tolerância na conferência do boleto" aceita diferenças pequenas (arredondamento, tarifa). Confirmar o valor.
- Financeiro: a conferência usa o valor original dos títulos vinculados (o que as ordens de compra somam), antes de juros, multa ou desconto da baixa. Confirmar se juros de atraso cobrados no boleto devem ser aceitos pelo financeiro ou só pelo diretor.
- Medição de terceiros: locação mensal em período quebrado. Dentro de um mês, o sistema paga dias de vigência ÷ dias do mês; período que atravessa meses, meses cheios + dias restantes ÷ 30 (a planilha modelo usa 30 como hipótese). Confirmar no contrato.
- Medição de terceiros: horas pagas = horas trabalhadas + horas à disposição da obra; horas à disposição do proprietário e parada mecânica não são pagas. Confirmar a franquia e o mínimo de cada contrato.
- Medição de terceiros: períodos sobrepostos no mesmo contrato são permitidos com aviso (para medição complementar); a regra "Bloquear medições com período sobreposto" passa a recusar.
- Medição de terceiros: a assinatura pelo link ou o documento do terceiro anexado liberam o envio; a regra "Exigir assinatura digital do terceiro" torna a assinatura obrigatória. Confirmar se o cliente quer certificado ICP-Brasil ou plataforma de assinatura.
- Medição de terceiros: o diesel fornecido é descontado pelo preço médio das compras dos 90 dias anteriores, salvo valor digitado. Confirmar o preço de cada contrato.

- Folga de pagamento: o alerta conta dias corridos desde a última folga (padrão 60, aviso 10 dias antes; os dois números são regras da empresa). Confirmar se a contagem deve ser por dias corridos ou por dias efetivamente trabalhados.
- Equipamentos durante a folga: o padrão é "à disposição da obra" (pagos). Confirmar a regra de cada contrato.
- Dia de manutenção mecânica: continua valendo a franquia do contrato; para não pagar o dia, marque "à disposição do proprietário".
- Estoque com ticket: o ticket dá a entrada na data da entrega; a nota que recebe tickets deixa de entrar no saldo e passa a valer só para o custo. Confirmar com o cliente se é assim que o fechamento com o fornecedor é feito.
- Frete do ticket: o valor da viagem fica calculado e resumido por transportador e a quantidade (t·km ou viagens) é sugerida na medição do terceiro. Confirmar se o pagamento segue o preço do contrato ou o preço do cadastro do veículo quando os dois existirem (hoje vale o contrato).
- Desconto na medição do terceiro (diesel, peças, serviços fornecidos pela obra): o padrão reduz só o valor a pagar; a regra "Desconto na medição do terceiro" faz abater também o custo do serviço. Confirmar qual a empresa usa.
- Pagamento por produção com equipamento no contrato: contam os lançamentos de produção daquele equipamento e, quando o lançamento não tem equipamento, os dos dias em que ele foi apontado no serviço. Confirmar se é assim que a recicladora é medida.
- DT mínimo das viagens: passou a valer por viagem (cada viagem paga no mínimo a distância mínima), não sobre a média do dia.
- Resumo diário: a justificativa é exigida quando algum serviço fica abaixo de 85% do planejado (regra "Eficiência mínima sem justificativa no resumo diário"). Confirmar o percentual.
- Combustível: o alerta usa o desvio de consumo do cadastro da obra (padrão 10%); a planilha modelo usa 15%. Confirmar o percentual por obra.
- Combustível: a foto do abastecimento é opcional por padrão (regra "Exigir foto no lançamento do abastecimento"). Confirmar se passa a obrigatória.
- Combustível: o valor do abastecimento usa o preço médio das compras dos 90 dias anteriores. Confirmar se o cliente prefere o preço da última compra.
- Requisições: quem aprova. O padrão é engenheiro ou diretor, sem limite de valor; as regras "Quem aprova a requisição de compra" e "Valor máximo da requisição que o engenheiro aprova" mudam isso. Confirmar a alçada.
- Requisições: manutenção preventiva em equipamento de terceiro fica por conta da obra (como na planilha modelo); a regra "Manutenção preventiva em equipamento de terceiro" faz descontar do dono do equipamento. Confirmar.
- Requisições: o custo de fornecimento e manutenção entra na obra no fechamento mensal do fornecedor, não na data de cada requisição. Confirmar se o cliente prefere o custo na data da compra.
- Requisições: a autorização vale 7 dias a partir da aprovação (regra "Validade da autorização de compra"). Confirmar o prazo.
- Apontador: o perfil foi limitado às fichas de campo, sem ver valores. Confirmar se ele também deve lançar abastecimento, apontamento de equipamento ou diário, e se cada apontador vê só as próprias fichas (regra "Apontador vê só as fichas que ele mesmo criou", desligada por padrão).
- Travas de cadastro: confirmar a lista do que bloqueia (hoje: fornecedor sem CNPJ ou CPF, trecho sem estacas, equipamento alugado sem locador e valor, compra e contrato com fornecedor sem documento) e o que apenas avisa.
- Leitura por foto: confirmar quem contrata o serviço de IA e o teto de uso (regra "Limite de leituras por foto por dia, por obra", padrão 200). As fotos e PDFs lidos são enviados a esse serviço, e o modelo usado exige conta com retenção de dados de 30 dias (não funciona em conta com retenção zero); confirmar se a empresa aceita isso para notas e fichas.
- Divergências: confirmar a tolerância entre quantidade lançada e dimensões (padrão 5%) e a jornada diária dos equipamentos (sem padrão; em zero a jornada não é conferida).


## Planilha modelo "Apontamentos e indicadores de pavimentação" (recebida em 23/12/2026)

Planilha com dados fictícios, usada só como modelo de telas e de cálculo: nada dela foi carregado na plataforma. Tem 24 abas; a tabela mostra onde cada uma está ou vai entrar.

| Aba da planilha | Na plataforma | Situação |
|---|---|---|
| Diário de obra | Diário e resumo do dia | Entregue no lote 6 |
| Resumo diário | Diário e resumo do dia (resumo do dia e quadro do mês) | Entregue no lote 6 |
| Ap Equipamentos | Equipamentos e diesel, apontamento diário | Entregue no lote 2; a conferência de trabalhadas + parada + à disposição contra a jornada está na aba Divergências (lote 12), com a regra "Jornada diária dos equipamentos" |
| Ap Transporte | Materiais e estoque, entradas por ticket | Entregue no lote 3 |
| Ap Camadas | Fichas de BGS e reciclagem; valor por produção em Contratos de terceiros | Entregue nos lotes 4 e 5 |
| Ap Ligantes | Fichas de imprimação, pintura, TSD e micro, com taxa pela bandeja | Entregue no lote 4; taxa de projeto e tolerância ficam no cabeçalho da ficha, não no cadastro do serviço |
| Ap Asfalto | Ficha de aplicação de CBUQ | Entregue nos lotes 4 e 5; falta o campo de temperatura na descarga |
| Ap Qualidade e Ensaios | Relatórios e painéis, aba Qualidade: tipos de ensaio com limite mínimo e máximo e resultados por data, serviço e estaca | Entregue no lote 11 |
| Ap Combustível | Equipamentos e diesel, aba Abastecimentos | Entregue no lote 7 |
| Requisições | Tela "Requisições de compra" com número, fornecedor, prefixo (equipamento), tipo, descrição, valor, quem aprovou e efeito na medição (lote 8) | |
| Medição | Contratos de terceiros, aba "Medições do período": medição por equipamento com horas, paradas, disponibilidade, utilização e memória de cálculo (lote 9) | Tabela única de indicadores por equipamento: entregue no lote 11 (Relatórios e painéis, aba Equipamentos e caminhões) |
| Avanço físico | Relatórios e painéis, aba Avanço por estacas: grupos de 25 estacas com percentual por camada, etapa e excesso ou falta de material | Entregue no lote 11 |
| Painel e Indicadores | Relatórios e painéis: indicadores do período, produção por serviço com médias e previsão de término, custo direto por serviço e pendências a revisar | Entregue no lote 11 |
| Parâmetros | Cadastro da obra, usina e Regras da empresa | Estacas, comprimento, densidade e folga já existem |
| Serviços, Equipamentos, Origens, Materiais | Cadastros, Planejamento, Depósitos e Estoque | Existem; meta por dia entra pela programação do dia ou pelo plano anual |
| Traço e consumo | Fechamento por serviço (Relatórios e painéis): material previsto = produção × taxa do recurso “por unidade de serviço” do planejamento, comparado ao aplicado | Entregue no lote 11; o consumo por unidade é o do planejamento, não um cadastro de traço à parte |

Diferenças de regra entre a planilha e a plataforma, a confirmar:

- Tolerância de espessura do CBUQ: a planilha usa ± 5% da massa prevista por carga; a plataforma usa ± cm sobre a espessura de projeto, por linha e na média.
- Locação mensal: a planilha divide por 30 dias fixos e paga pelas horas até a jornada de 8 h; a plataforma segue a garantia de horas e os dias do contrato de locação.
- Eficiência: a planilha compara com meta por dia × dias com produção; a plataforma compara dia a dia com a programação do dia (ou o plano anual) e mostra 0% no dia programado sem produção.
- Requisições: na planilha só adiantamento (desconta) e crédito (soma) alteram a medição; fornecimento e manutenção preventiva não alteram. A própria planilha pede para confirmar essa regra com a obra.

## Verificação pelas telas a partir do sistema vazio (24/12/2026)

As seções acima foram conferidas de novo, desta vez sem ler código: em uma cópia local da plataforma, vazia como a de produção (só serviços, centros de custo, modelos de checklist e tabelas de folha), cada item do documento do cliente foi executado pelas telas, com o perfil do setor que vai fazer aquele lançamento (presidência, engenharia, controller, ADM de equipamentos, apontador, DP, ADM da obra e financeiro). Os dados usados são fictícios e ficaram só na cópia local; nada foi carregado em produção.

### Resultado por seção

| Seção | O que foi executado pelas telas | Resultado |
|---|---|---|
| 1. Cadastros | Empresa, obra com rodovia e estacas (estaca de 20 m), trecho, insumos, fornecedores, funções, depósitos (usina com traço e densidade, jazida, caixa de empréstimo, tanque), equipe, preço e distância por fornecedor, caminhão de carreteiro com cubagem pelas medidas da caçamba, período previsto e materiais por serviço, itens do contrato, admissão completa de colaborador, frota (alugado, próprio, com data de saída), contrato de terceiro com itens e aprovação | Atende |
| 2. Apontamento de equipamentos | Checklist de entrada com fotos, itens e assinaturas; apontamento com operador, leituras e horas; manutenção com descrição; dia parado à disposição da obra e do proprietário; folga de pagamento por período; alerta de 60 dias sem folga | Atende |
| 3. Materiais, estoque e transporte | Entrada por ticket com fornecedor, material, caminhão, depósito, serviço e transporte contratado; distância e frete calculados sozinhos; transferência entre depósitos; saldos e produção sem baixa | Atende |
| 4. Produção diária | Fichas do apontador (24 tipos), ficha de viagens puxando caminhão, cubagem e estacas do cadastro; conferência do controller lança na produção; produção direta com item, lado, estacas, largura, espessura, equipamento e material; programação do dia | Atende |
| 5. Cálculos automáticos | Distância, momento de transporte, volume por cubagem, área, eficiência, valor da medição (apurado + créditos − adiantamentos − descontos) | Atende |
| 6. Resumo diário | Montado sozinho com condição do dia, horas, parada mecânica, diesel, serviços (planejado, realizado, eficiência, acumulado) e ocorrências; validação pelo controller com justificativa quando o dia programado não teve produção | Atende; o envio por e-mail depende do serviço de e-mail da empresa |
| 7. Combustível | Entrada de diesel no tanque, abastecimento por equipamento com foto, saldo do tanque, tabela mensal | Atende |
| 8. Requisições de compra | Requisição classificada (adiantamento) com valor exato e contrato do terceiro; aprovação do engenheiro; autorização de compra; fechamento mensal por fornecedor | Atende |
| 9. Medição de terceiros | Medição por contrato e período reunindo viagens das fichas e requisições; memória de cálculo; adiantamento abatido ou deixado para a próxima; link para o terceiro conferir e assinar sem login; aprovação do engenheiro e do diretor | Atende |
| 10. Financeiro | Conta a pagar nasce da medição aprovada, sem redigitar, com fornecedor, item, mês de referência, centro de custo e observação; conta bancária; baixa do pagamento | Atende no que foi executado; boleto × ordens e conciliação não foram repetidos neste ensaio (cobertos pelos testes de aceite); remessa e retorno bancário dependem da homologação com o banco |
| 11. Relatórios e painéis | Produção (dia, 7 dias, mês, acumulado, médias, previsão de término), equipamentos e caminhões, fechamento por serviço, avanço por grupo de 25 estacas, qualidade, divergências, painel da obra | Atende |
| 12. Acesso e controle | Menu de cada setor (o apontador vê só as fichas e o campo sem internet); travas de cadastro incompleto recusando fornecedor sem CNPJ; relatório de divergências | Atende no que foi executado; a leitura de foto por IA não foi executada, depende da chave da empresa |
| 13. Etapas seguintes | Campo sem internet, integrações, orçamento e projeção: as telas e todos os formulários abrem sem erro no sistema vazio (varredura das 32 telas); a gravação é coberta pelos testes de aceite do banco, não por este ensaio de telas | Abre sem erro; bomba e balança dependem dos fornecedores dos sistemas |

### Defeitos de primeiro uso encontrados e corrigidos nesta verificação

Nenhum item do documento estava faltando. O que apareceu foram bloqueios de quem começa do zero, que o ambiente de demonstração escondia:

1. **Tela de obra sem obra cadastrada.** Todas as telas de obra mostravam o mesmo aviso de primeiros passos. Agora cada uma traz o formulário para cadastrar a primeira obra ali mesmo e abre em seguida.
2. **Cadastro novo não aparecia nos outros formulários da mesma tela.** Um fornecedor ou caminhão recém-cadastrado só aparecia nas listas de escolha depois de recarregar a página. Agora toda lista é atualizada depois de qualquer gravação.
3. **Equipamento que já estava na obra antes do sistema.** O apontamento só era aceito a partir da data do checklist de entrada. A diretoria ou a engenharia passam a informar, no checklist em rascunho, a data real de entrada com o motivo; fica gravado no checklist e na auditoria (migração 0132).
4. **Aviso de previsto × aplicado no lançamento direto de produção.** Existia só nas fichas do apontador. Agora o formulário de produção avisa quando a espessura ou a quantidade lançada sai da tolerância da obra; o lançamento continua aceito.
5. **Medições do período sem as ações de envio e aprovação.** A lista só abria a medição; enviar, aprovar e devolver ficavam em outra tela. Agora estão na própria lista, com as mesmas regras.
6. **Lista de escolha vazia sem explicação.** Formulários que dependem de um cadastro ainda inexistente (equipamento, fornecedor, material, depósito, colaborador, função, contrato) agora dizem, embaixo do campo, onde fazer esse cadastro.
7. **CNPJ ou CPF do fornecedor.** Já era obrigatório pela regra da empresa, mas o campo não estava marcado; agora aparece com o asterisco quando a regra está ligada.
8. **Contrato de terceiro com número repetido.** Dois contratos em aberto com o mesmo número na mesma obra passam a ser recusados, com a orientação de abrir o existente (migração 0133).

### Como foi conferido

- Testes de aceite do banco: 81 arquivos, todos passando, já com as migrações 0132 e 0133 e com casos novos para a data real de entrada e para o número de contrato repetido.
- Ensaio pelas telas com Playwright, nos oito perfis, do banco vazio até a conta a pagar baixada.
- Não conferido: o acesso com as contas reais no site publicado (as senhas são dos usuários) e o envio real de e-mail, remessa bancária e leitura por IA, que dependem das chaves e homologações da empresa listadas em `docs/definicoes-pendentes-cliente.md`.


## Verificação geral de funcionamento (26/12/2026)

Conferência completa do que está publicado, sem carregar nenhum dado em produção.

### O que foi conferido

- Banco de produção: 145 tabelas (todas com regra de acesso por linha), 423 funções, 305 gatilhos, 293 políticas e 8 visões, idênticos ao que as migrações do repositório produzem. Rotinas agendadas (backup diário e resumo diário) sem falha nos últimos 7 dias; nenhuma resposta de erro nas últimas 24 horas.
- Testes de aceite do banco: 95 arquivos, todos passando com o relógio de hoje e também com o relógio do banco adiantado para janeiro e para março de 2027 (virada do mês, do período do ponto e do ano).
- Telas, com Playwright, nos oito perfis: 122 telas e 323 abas abertas com dados de demonstração e as mesmas telas com o sistema vazio, como está em produção, sem erro de página nem resposta recusada.

### Defeitos encontrados e corrigidos

1. **"Hoje" virava às 21h de Brasília.** O banco roda em UTC e 23 funções e 9 valores padrão de data usavam a data do servidor: baixa de título, programação de DGP, fechamento de ponto e de mês, movimento de estoque e outros lançados entre 21h e meia-noite caíam no dia seguinte (e, no dia 25 ou no último dia do mês, na competência seguinte). Todos passam a usar o dia de Brasília (migração 0149). O mesmo ajuste foi feito nas telas que calculavam o mês atual ou o anterior pela hora UTC (Contábil, Impostos, Colaboradores, Outros custos e o pacote do aplicativo de campo).
2. **Divergências "foto × lançado" fora do mês.** O período filtrava pelo dia em que a foto foi lida, não pela data da ficha, do ticket, da nota ou do abastecimento: uma ficha de 30/12 fotografada em 02/01 saía de dezembro. Passa a valer a data do lançamento (migração 0150).
3. **Permissão de visitante em 14 tabelas e visões.** Tabelas criadas depois da migração 0003 tinham herdado a permissão padrão do Supabase para quem não entrou. As regras de acesso por linha já impediam a leitura; a permissão em si foi retirada e as próximas tabelas já nascem sem ela (migração 0149).
4. **Aviso vermelho "Dia sem produção" sem obra cadastrada.** O resumo do dia pedia o motivo de parada mesmo quando ainda não existe obra; o aviso só aparece quando há obra.
5. **Seis testes de aceite presos a dezembro de 2026** foram refeitos para valer em qualquer data; a plataforma já respondia certo nesses casos.

### Não conferido

- Entrada com as contas reais no site publicado (as senhas são dos usuários) e o uso com dados reais, que são lançados pela própria empresa.
- Envio real de e-mail, remessa e retorno bancário e leitura de foto por IA, que dependem das chaves e homologações da empresa listadas em `docs/definicoes-pendentes-cliente.md`.

## Diagnóstico e melhorias (31/12/2026)

Análise do que está publicado (banco, registros de erro, avisos do verificador do serviço de banco, cópias de segurança, site e código), nova comparação com os dois documentos do cliente e aplicação das melhorias que não dependem da empresa. Nenhum dado foi carregado em produção.

### Diagnóstico

| Frente | O que foi encontrado | Situação |
|---|---|---|
| Funcionamento | Nenhuma resposta de erro da API, do banco ou da entrada nas últimas 72 horas. Backup diário e resumo diário: 14 execuções em 7 dias, nenhuma falha. No uso real de 30/12, feito de um celular, 192 chamadas responderam em 103 ms na média e 640 ms no pior caso. | Sem defeito |
| Banco | 147 tabelas, todas com regra de acesso por linha; 432 funções; 322 gatilhos ativos; 25,9 MB. O verificador do serviço apontava 15 funções sem caminho de busca fixo, 19 chaves estrangeiras sem índice e funções de gatilho com permissão de execução para visitante (19) e para usuário (54). | Corrigido (migração 0155) |
| Acesso | Das cerca de 270 funções privilegiadas que um usuário pode chamar, 53 não trazem a conferência de setor no próprio corpo. Foram classificadas uma a uma pelo que devolvem e pelas tabelas que tocam: 6 são das páginas públicas (checklist do dono, convite, assinatura da medição, recebimento das integrações); 15 de relatório e as 4 que gravam conferem o setor por função interna (o corpo destas foi lido); as demais devolvem um único valor de cálculo (percentual de imposto, cubagem, período do ponto, regra) a partir do identificador interno do registro e não listam nada. Risco baixo; nada foi alterado. Uma conta que aguarda liberação foi testada nas 155 tabelas e visões: enxerga só a própria linha de perfil e o próprio vínculo. | Sem defeito |
| Site | A entrada baixava um arquivo único de 1,6 MB (449 KB transferidos) com as 32 telas, mesmo para quem usa uma só. | Corrigido (telas sob demanda) |
| Celular | 34 telas, 96 abas e 61 janelas de lançamento conferidas em 390 px de largura, nos perfis diretor e apontador: nenhum corte lateral. | Sem defeito |
| Alimentação | 3 contas (2 superadministradores) e 2 reservas de superadministrador abertas; nenhuma obra, colaborador ou fornecedor cadastrado. A plataforma ainda não começou a ser alimentada pela empresa. | Depende da empresa |

### Melhorias aplicadas

1. **Telas baixadas quando são abertas.** A entrada passa a baixar 658 KB (cerca de 190 KB transferidos, 58% a menos) com o painel, os primeiros passos e o que o uso sem internet precisa (campo, fichas e requisições); as outras 29 telas ficam em arquivos próprios de 2 a 105 KB, baixados na primeira vez em que a tela é aberta. O aplicativo instalado continua guardando todos os arquivos da versão, então qualquer tela abre sem internet depois da primeira visita. Quando uma versão nova é publicada com a página antiga aberta, a página recarrega sozinha uma única vez; sem internet, aparece o aviso com "Tentar de novo".
2. **Higiene do banco (migração 0155).** Índice nas 19 chaves estrangeiras que não tinham; caminho de busca fixo nas 15 funções que faltavam; retirada da permissão de execução das 88 funções de gatilho para visitante, usuário e público (o gatilho dispara do mesmo jeito, quem o dispara é o banco). No verificador do serviço: funções sem caminho fixo de 15 para 0; chaves sem índice de 19 para 0; funções privilegiadas executáveis por visitante de 24 para 7 (as 7 públicas de propósito); por usuário de 322 para 270.
3. **Teste de aceite permanente** (`tests/aceite_higiene_banco.sql`): toda tabela tem regra de acesso por linha, toda chave estrangeira tem índice, toda função tem caminho de busca fixo e nenhuma função de gatilho é executável pela API. Uma migração futura que fuja disso é barrada no teste.

### Comparativo com os documentos do cliente

| Documento | Posição | O que falta |
|---|---|---|
| Funcionalidades necessárias (14 seções) | Os 13 lotes foram entregues e as 13 seções funcionais atendem pelas telas (verificação de 24/12/2026, mantida). | Envio do resumo diário pelo servidor (serviço de e-mail da empresa); leitura de foto por IA (chave da empresa); bomba, frota e balança (a empresa informar os sistemas); orçamento, previsto × gasto e projeção da seção 13.3 (regras a detalhar em reunião, como o próprio documento diz). |
| Especificação funcional (12 módulos, 29 anexos) | 81 pontos atendidos, 11 atendidos como regra configurável, 2 em parte, nenhum em aberto, 4 dependem do cliente. | Em parte: e-mail automático ao dono do equipamento (serviço de e-mail) e senha forte conferida só na tela (política de senha do serviço). Do cliente: fichas em branco definitivas, validação do Projetado I e II com um mês real, plano de contas do contador e as definições de `docs/definicoes-pendentes-cliente.md`. |

Nenhuma exigência dos dois documentos ficou sem atendimento por falta de desenvolvimento; o que falta depende de definição, chave, contratação ou homologação da empresa.

### Recomendações que não foram aplicadas

- **Dependem do painel dos serviços (a empresa ou a DRAP, com acesso ao painel):** cabeçalhos de segurança do site (proibição de moldura, política de referência, de permissões e de conteúdo; hoje o serviço envia só HSTS e nosniff) e tamanho mínimo e composição da senha no serviço de entrada. A proteção contra senha vazada é recurso do plano pago e não será ativada.
- **Dependem da empresa:** serviço de e-mail próprio. O serviço padrão tem limite baixo de envios por hora; quando os acessos dos colaboradores forem criados em série, parte das confirmações pode atrasar.
- **Para fazer com janela de teste:** troca da ferramenta de montagem do site (Vite 5 para a versão atual). Os avisos de segurança dessa ferramenta atingem só o servidor de desenvolvimento, não o site publicado.
- **Sem ganho agora:** juntar os 102 pares de políticas de leitura e escrita e rever os índices sem uso só faz sentido com volume de dados; com o banco vazio não há o que medir.
- **Opcional:** o esquema `arquivo_demo` (dados de demonstração guardados, 1,1 MB, fora do alcance da API) pode ser apagado quando a empresa confirmar que não precisa mais deles.

### Como foi conferido

- Testes de aceite do banco: 99 arquivos, todos passando sobre a cópia local com a migração 0155.
- Telas, com Playwright: 122 telas e 323 abas nos oito perfis, sem erro de página nem resposta recusada; pacote publicado local com as 32 telas do menu abrindo, cada uma baixando o próprio arquivo, uso sem internet de uma tela ainda não aberta, arquivo ausente (uma recarga e, se continuar ausente, aviso com nova tentativa) e as duas páginas públicas.
- Produção, depois da migração: nenhuma função de gatilho executável pela API, nenhuma função sem caminho fixo, nenhuma chave sem índice, nenhum índice inválido, 322 gatilhos ativos como antes.

### Não conferido

- Entrada com as contas reais no site publicado (as senhas são dos usuários) e o tempo de carregamento em celular real com sinal fraco; a redução foi medida pelo tamanho transferido.
- Criação de conta em produção depois da migração: o disparo dos gatilhos sem a permissão de execução foi provado na cópia local, com um papel que só alcança o esquema das contas.
