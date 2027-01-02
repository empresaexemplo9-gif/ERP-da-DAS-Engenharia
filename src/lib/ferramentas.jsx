// Ferramentas que o painel de controle liga e desliga. Só o superadministrador altera (pages/PainelControle); para as
// demais contas, o que está desligado some do menu, das abas e dos botões. Nada é apagado: religou, volta.
// Três tipos de chave: "tela:<id>" (item do menu), "aba:<tela>.<aba>" (aba de uma tela) e "recurso:<id>" (recurso geral,
// que aparece em mais de uma tela). Tudo nasce ligado; o banco guarda só o que já foi alterado (migração 0159).
//
// Esta é a lista oficial das abas: as telas desenham as abas a partir daqui (abasDe), então uma aba nova já nasce no painel.
// Ao criar uma aba, inclua-a aqui. Ao criar um recurso geral, inclua-o em RECURSOS e condicione o botão a ligada('recurso:<id>').

export const ABAS = {
  fichas: [['fichas', 'Fichas'], ['car', 'Resumo de carreteiros']],
  equipamentos: [['chk', 'Checklists'], ['apont', 'Apontamento diário'], ['abast', 'Abastecimentos'], ['oc', 'Ocorrências'], ['med', 'Medição e consumo do mês'], ['cartao', 'Cartão combustível'], ['frota', 'Cadastro de frota'], ['mod', 'Modelos de checklist']],
  requisicoes: [['req', 'Requisições'], ['fech', 'Fechamento por fornecedor']],
  integracoes: [['caixa', 'Caixa de entrada'], ['importar', 'Importar arquivo'], ['chaves', 'Chaves de integração']],
  estoque: [['saldo', 'Saldo por depósito'], ['ent', 'Entradas por ticket'], ['mov', 'Movimentos'], ['cxa', 'Comprado × aplicado'], ['dep', 'Depósitos']],
  terceiros: [['contratos', 'Contratos'], ['periodo', 'Medições do período']],
  colaboradores: [['col', 'Colaboradores e admissão'], ['eq', 'Equipes'], ['fer', 'Feriados'], ['cfg', 'Configuração do ponto'], ['rel', 'Previsto × pago']],
  ponto: [['dia', 'Lançar o dia'], ['mapa', 'Mapa do mês'], ['resumo', 'Resumo por colaborador'], ['acima', 'Horas acima do limite'], ['extras', 'Lançamentos complementares']],
  alimentacao: [['conf', 'Conferência do período'], ['pedido', 'Pedido do dia'], ['regras', 'Fornecedores e preços']],
  folha: [['folha', 'Folha do mês'], ['rub', 'Rubricas'], ['tab', 'Tabelas e encargos']],
  eventos: [['ferias', 'Férias'], ['decimo', '13º salário'], ['rescisao', 'Rescisão']],
  relatorios: [['producao', 'Produção'], ['equip', 'Equipamentos e caminhões'], ['fechamento', 'Fechamento por serviço'], ['avanco', 'Avanço por estacas'], ['qualidade', 'Qualidade'], ['diverg', 'Divergências']],
  financeiro: [['pagar', 'Contas a pagar'], ['receber', 'Contas a receber'], ['fluxo', 'Fluxo de caixa'], ['bancos', 'Bancos e conciliação'], ['caixa', 'Caixa da obra']],
  impostos: [['apur', 'Apuração do mês'], ['mun', 'ISS por município'], ['fed', 'Tributos federais'], ['ret', 'Retenções na NF'], ['adm', 'Administração central']],
  contabil: [['bal', 'Balancete'], ['raz', 'Razão'], ['lan', 'Lançamentos'], ['conc', 'Gerencial × contábil'], ['apoio', 'Apoio ao fechamento'], ['dep', 'Depreciação'], ['plano', 'Plano de contas e de-para']],
  cadastros: [['empresa', 'Empresa'], ['obras', 'Obras'], ['trechos', 'Trechos da obra'], ['cnpj', 'Empresas e CNPJs'], ['neg', 'Negociações de preço'], ['servicos', 'Serviços'], ['ccs', 'Centros de custo'], ['gcc', 'Grupos (GCC)'],
    ['param', 'Parâmetros com vigência'], ['insumos', 'Insumos'], ['fornecedores', 'Fornecedores'], ['funcoes', 'Funções'], ['indices', 'Índices de reajuste'], ['pend', 'Pendências']],
  microsoft: [['conexao', 'Minha conexão'], ['receber', 'Receber'], ['config', 'Configuração'], ['contas', 'Contas vinculadas'], ['servidor', 'Servidor e avisos'], ['envios', 'Envios']],
}

export const RECURSOS = [
  { id: 'excel', nome: 'Exportar para Excel', d: 'Botão “Excel” no alto de todas as telas' },
  { id: 'pdf', nome: 'Gerar PDF', d: 'Botão “PDF” no alto de todas as telas' },
  { id: 'avisos', nome: 'Avisos (sino)', d: 'Sino no alto das telas, com o que espera ação de cada pessoa' },
  { id: 'leitura_foto', nome: 'Leitura por foto', d: 'Preenche fichas, abastecimentos, tickets e notas a partir da foto ou do PDF' },
  { id: 'importar_planilha', nome: 'Carga por planilha', d: 'Importar planilha e baixar modelo nas listas de cadastro e na carga inicial de colaboradores' },
  { id: 'convites', nome: 'Convites (link de criação de conta)', d: 'Seção de convites em “Usuários e acessos”' },
  { id: 'backup_computador', nome: 'Backup no computador', d: 'Cópia dos dados e dos anexos numa pasta do computador, em “Usuários e acessos”' },
]

export const chaveAba = (tela, aba) => `aba:${tela}.${aba}`

// Estado recebido do banco na entrada (App). "vale" diz se o que está desligado se aplica a quem está usando:
// não se aplica ao superadministrador, que vê tudo, a não ser quando ele pede para ver como a empresa vê.
let desligadas = new Set(); let vale = true
export const definirControle = (lista, aplicar) => { desligadas = new Set(lista || []); vale = aplicar !== false }

// para quem está usando agora
export const ligada = (chave) => !vale || !desligadas.has(chave)
// uma tela com todas as abas desligadas não tem o que mostrar: conta como desligada
const semAbas = (tela, fora) => !!ABAS[tela] && ABAS[tela].every(([a]) => fora(chaveAba(tela, a)))
export const telaLigada = (id) => ligada('tela:' + id) && !semAbas(id, (c) => !ligada(c))
// o que está gravado, independente de quem olha (o superadministrador enxerga a tela, mas com a marca de desligada)
export const desligadaNoPainel = (chave) => desligadas.has(chave)
export const telaDesligadaNoPainel = (id) => desligadas.has('tela:' + id) || semAbas(id, (c) => desligadas.has(c))

// Abas de uma tela, na ordem do catálogo, sem as desligadas. "pode" restringe por setor: { rel: eh('diretor', 'dp') }.
// Para o superadministrador as desligadas continuam na tela, com a marca.
export function abasDe(tela, pode = {}) {
  return (ABAS[tela] || []).filter(([id]) => (!(id in pode) || !!pode[id]) && ligada(chaveAba(tela, id)))
    .map(([id, nome]) => (desligadas.has(chaveAba(tela, id))
      ? [id, <span key={id} className="aba-desl" title="Desligada para a empresa no painel de controle">{nome}<i>desligada</i></span>] : [id, nome]))
}
// a aba em uso: a escolhida, se ainda existir para esta pessoa; senão a primeira disponível
export const abaValida = (abas, escolhida) => (abas.some(([id]) => id === escolhida) ? escolhida : abas.length ? abas[0][0] : escolhida)

// quando nenhuma aba da tela sobra para o setor da pessoa
export function SemAbas() {
  return <section className="bloco"><div className="bloco-topo"><h3>Nenhuma ferramenta desta tela está ativa para o seu setor</h3></div>
    <p className="nota">As abas desta tela não estão ativas no momento. Fale com a presidência ou a diretoria da empresa.</p></section>
}

// nome de uma chave, para o histórico e a confirmação do painel: "Financeiro → Bancos e conciliação"
export function nomeDaChave(chave, telas = []) {
  const [tipo, resto = ''] = String(chave).split(':'); const nomeTela = (id) => telas.find((t) => t.id === id)?.nome || id
  if (tipo === 'tela') return nomeTela(resto)
  if (tipo === 'aba') { const [t, a] = resto.split('.'); return `${nomeTela(t)} → ${(ABAS[t] || []).find(([id]) => id === a)?.[1] || a}` }
  if (tipo === 'recurso') return RECURSOS.find((r) => r.id === resto)?.nome || resto
  return chave
}
