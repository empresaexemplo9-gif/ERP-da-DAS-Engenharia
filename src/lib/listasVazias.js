// Sistema recém-implantado: muitos formulários dependem de um cadastro que ainda não existe.
// Quando uma lista de escolha está vazia, o campo passa a dizer onde cadastrar, em vez de ficar mudo.
// Só marca um atributo no rótulo (o texto sai pelo CSS), sem mexer nos elementos que o React controla.
const ONDE = [
  [/item do contrato/i, 'Nenhum item no contrato da obra. Cadastre em Contrato e RPFO.'],
  [/contrato/i, 'Nenhum contrato de terceiro aprovado. Cadastre e aprove em Contratos de terceiros.'],
  [/colaborador|operador|motorista|encarregado/i, 'Nenhum colaborador ativo nesta obra. Faça a admissão em Colaboradores e admissão.'],
  [/fun[çc][ãa]o/i, 'Nenhuma função cadastrada. Cadastre em Cadastros › Funções.'],
  [/equipe/i, 'Nenhuma equipe nesta obra. Cadastre em Colaboradores e admissão › Equipes.'],
  [/caminh[ãa]o|ve[íi]culo/i, 'Nenhum caminhão cadastrado. Cadastre em Cadastros › Fornecedores › Veículos de terceiros.'],
  [/dep[óo]sito|tanque|usina|jazida/i, 'Nenhum depósito nesta obra. Cadastre em Materiais e estoque › Depósitos.'],
  [/material|insumo|combust/i, 'Nenhum material cadastrado. Cadastre em Cadastros › Insumos.'],
  [/equipamento|frota/i, 'Nenhum equipamento cadastrado. Cadastre em Equipamentos e diesel › Cadastro de frota.'],
  [/fornecedor|locador|transportador|terceiro|subempreiteiro|carreteiro/i, 'Nenhum fornecedor cadastrado. Cadastre em Cadastros › Fornecedores.'],
  [/conta banc|conta de/i, 'Nenhuma conta bancária. Cadastre em Financeiro › Bancos e conciliação.'],
  [/empresa|cnpj/i, 'Nenhuma empresa cadastrada. Cadastre em Cadastros › Empresas e CNPJs.'],
  [/servi[çc]o/i, 'Nenhum serviço ativo. Cadastre em Cadastros › Serviços.'],
  [/centro de custo|^cc\b/i, 'Nenhum centro de custo. Cadastre em Cadastros › Centros de custo.'],
]
function marcar() {
  document.querySelectorAll('.modal select, .dialogo select').forEach((s) => {
    const rot = s.closest('label'); if (!rot) return
    const vazia = !s.disabled && [...s.options].filter((o) => o.value !== '').length === 0
    if (!vazia) { if (rot.dataset.vazia) { delete rot.dataset.vazia; delete rot.dataset.vaziaReq } return }
    const nome = (rot.querySelector('span')?.textContent || s.getAttribute('aria-label') || '').trim()
    const msg = (ONDE.find(([re]) => re.test(nome)) || [null, 'Esta lista ainda está vazia: falta fazer o cadastro correspondente.'])[1]
    if (rot.dataset.vazia !== msg) rot.dataset.vazia = msg
    const req = s.required || /\*\s*$/.test(nome); if (req) rot.dataset.vaziaReq = '1'; else delete rot.dataset.vaziaReq
  })
}
export function vigiarListasVazias() {
  let t = null; const agendar = () => { clearTimeout(t); t = setTimeout(marcar, 350) }   // espera as listas chegarem do servidor
  const obs = new MutationObserver(agendar); obs.observe(document.body, { childList: true, subtree: true })
  return () => { obs.disconnect(); clearTimeout(t) }
}
