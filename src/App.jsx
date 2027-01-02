import { useEffect, useRef, useState, createContext, useContext } from 'react'
import { sb, q, configurado, modoTeste, idTeste, OBRA_VAZIA, definirSemObra } from './lib/sb'
import { PERFIS, Erro, Avisos, Dialogos, Limite, Carregando, avisar, confirmar, senhaFraca } from './lib/util'
import { tabelasParaExcel } from './lib/xlsx'
import MenuMicrosoft, { IconeMicrosoft } from './lib/MenuMicrosoft'
import { lerConfig, servicoPronto, SERVICOS_DO_MENU, aoSair as sairDaMicrosoft, entradaMicrosoft } from './lib/ms'
import Painel from './pages/Painel'
import Requisicoes from './pages/Requisicoes'
import { PortaDuasEtapas, DuasEtapas, NovaSenha } from './lib/DuasEtapas'
import Fichas from './pages/Fichas'
import Campo from './pages/Campo'
import Inicio, { PrimeiraObra, SemObra, SETORES } from './pages/Inicio'
import { vigiarListasVazias } from './lib/listasVazias'
import { usuarioGuardado, lerPacote, montarPacote, apagarPacote, sincronizar, pendentes, aoMudarFila, semRede, temCampo } from './lib/campo'
import { definirControle, ligada, telaLigada, telaDesligadaNoPainel, chaveAba } from './lib/ferramentas'

// Cada tela é baixada quando é aberta pela primeira vez, para a entrada do sistema ficar leve (pesa no celular e no sinal fraco).
// Ficam no pacote inicial o painel, os primeiros passos e o que o modo sem internet usa (campo, fichas e requisições).
// Se o arquivo não vier: com uma versão nova publicada e a página antiga aberta, o arquivo antigo já saiu do ar, então a
// página é recarregada uma vez; sem internet, aparece o aviso com "Tentar de novo".
const guarda = { get: () => { try { return sessionStorage.getItem('ear-recarga') } catch { return '1' } }, set: (v) => { try { v ? sessionStorage.setItem('ear-recarga', '1') : sessionStorage.removeItem('ear-recarga') } catch { /* sem armazenamento */ } } }
function sobDemanda(carrega) {
  let C = null
  return function TelaSobDemanda(props) {
    const [estado, setEstado] = useState(C ? 'ok' : 'carregando')
    useEffect(() => {
      if (estado !== 'carregando') return
      let vivo = true
      carrega().then((m) => { C = m.default; guarda.set(false); vivo && setEstado('ok') }, () => {
        if (navigator.onLine && !guarda.get()) { guarda.set(true); location.reload(); return }
        vivo && setEstado('erro') })
      return () => { vivo = false }
    }, [estado])
    if (C) return <C {...props} />
    if (estado === 'erro') return <div className="bloco"><h3>Não foi possível abrir esta tela</h3>
      <p className="nota">O sistema não conseguiu baixar esta tela. Confira a internet e tente de novo; nada do que já foi gravado se perde.</p>
      <div className="linha"><button onClick={() => setEstado('carregando')}>Tentar de novo</button><button className="sec" onClick={() => location.reload()}>Recarregar a página</button></div></div>
    return <Carregando />
  }
}
const Cadastros = sobDemanda(() => import('./pages/Cadastros'))
const Contrato = sobDemanda(() => import('./pages/Contrato'))
const Planejamento = sobDemanda(() => import('./pages/Planejamento'))
const Producao = sobDemanda(() => import('./pages/Producao'))
const ResumoDiario = sobDemanda(() => import('./pages/ResumoDiario'))
const Equipamentos = sobDemanda(() => import('./pages/Equipamentos'))
const Compras = sobDemanda(() => import('./pages/Compras'))
const Medicoes = sobDemanda(() => import('./pages/Medicoes'))
const OutrosCustos = sobDemanda(() => import('./pages/OutrosCustos'))
const Regras = sobDemanda(() => import('./pages/Regras'))
const Terceiros = sobDemanda(() => import('./pages/Terceiros'))
const Fechamento = sobDemanda(() => import('./pages/Fechamento'))
const Projecao = sobDemanda(() => import('./pages/Projecao'))
const Colaboradores = sobDemanda(() => import('./pages/Colaboradores'))
const Ponto = sobDemanda(() => import('./pages/Ponto'))
const Folha = sobDemanda(() => import('./pages/Folha'))
const Alimentacao = sobDemanda(() => import('./pages/Alimentacao'))
const Dgp = sobDemanda(() => import('./pages/Dgp'))
const Eventos = sobDemanda(() => import('./pages/Eventos'))
const Estoque = sobDemanda(() => import('./pages/Estoque'))
const Financeiro = sobDemanda(() => import('./pages/Financeiro'))
const Relatorios = sobDemanda(() => import('./pages/Relatorios'))
const Contabil = sobDemanda(() => import('./pages/Contabil'))
const Impostos = sobDemanda(() => import('./pages/Impostos'))
const Validar = sobDemanda(() => import('./pages/Validar'))
const AssinarMedicao = sobDemanda(() => import('./pages/AssinarMedicao'))
const Usuarios = sobDemanda(() => import('./pages/Usuarios'))
const Auditoria = sobDemanda(() => import('./pages/Auditoria'))
const Integracoes = sobDemanda(() => import('./pages/Integracoes'))
const Microsoft = sobDemanda(() => import('./pages/Microsoft'))
const PainelControle = sobDemanda(() => import('./pages/PainelControle'))

// quem chega pelo link de redefinição de senha do e-mail (o endereço traz a marca antes de a sessão ser montada)
// link de criação de conta enviado por quem tem acesso total: #convite=<código>
const conviteDoLink = () => (typeof window !== 'undefined' && (window.location.hash.match(/^#convite=([0-9a-f]{64})$/) || [])[1]) || null
const veioRedefinir = typeof window !== 'undefined' && /type=recovery/.test(window.location.hash + window.location.search)
// quem volta da entrada com a conta Microsoft sem conseguir entrar: o endereço traz o motivo (lido antes de a sessão ser montada)
const erroDaEntradaExterna = (() => { if (typeof window === 'undefined') return null
  const p = new URLSearchParams(window.location.hash.slice(1)); const b = new URLSearchParams(window.location.search)
  const cod = p.get('error_code') || b.get('error_code') || p.get('error') || b.get('error'); if (!cod) return null
  const d = (p.get('error_description') || b.get('error_description') || '').replace(/\+/g, ' ')
  return /getting user email|unverified email|email.*(not |un)(verified|confirmed)/i.test(d) ? 'A Microsoft não informou um e-mail verificado para esta conta. Use a conta da empresa, ou entre com e-mail e senha.'
    : /signups? not allowed|signup.*disabled/i.test(d) ? 'Ainda não há conta para este e-mail, e a criação de contas novas está fechada. Peça o acesso a quem tem acesso total.'
      : cod === 'access_denied' ? 'A entrada com a conta Microsoft foi cancelada ou não foi autorizada.'
        : 'Não foi possível entrar com a conta Microsoft' + (d ? ': ' + d.slice(0, 200) : '.') })()

export const Ctx = createContext(null)
export const useApp = () => useContext(Ctx)

const TELAS = [
  { id: 'painel', grupo: 'Obra', nome: 'Painel da obra', C: Painel, perfis: null },
  { id: 'contrato', grupo: 'Obra', nome: 'Contrato e RPFO', C: Contrato, perfis: ['diretor', 'engenheiro', 'controller', 'financeiro'] },
  { id: 'planejamento', grupo: 'Obra', nome: 'Planejamento', C: Planejamento, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'producao', grupo: 'Campo', nome: 'Produção diária', C: Producao, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'resumo', grupo: 'Campo', nome: 'Diário e resumo do dia', C: ResumoDiario, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'fichas', grupo: 'Campo', nome: 'Fichas do apontador', C: Fichas, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'campo', grupo: 'Campo', nome: 'Campo sem internet', C: Campo, perfis: ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'] },
  { id: 'equipamentos', grupo: 'Campo', nome: 'Equipamentos e diesel', C: Equipamentos, perfis: ['diretor', 'engenheiro', 'controller', 'adm_equip'] },
  { id: 'requisicoes', grupo: 'Campo', nome: 'Requisições de compra', C: Requisicoes, perfis: ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip', 'financeiro'] },
  { id: 'integracoes', grupo: 'Campo', nome: 'Integrações: bomba e balança', C: Integracoes, perfis: ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'] },
  { id: 'compras', grupo: 'Campo', nome: 'Compras e NF', C: Compras, perfis: ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip', 'financeiro'] },
  { id: 'estoque', grupo: 'Campo', nome: 'Materiais e estoque', C: Estoque, perfis: ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip'] },
  { id: 'terceiros', grupo: 'Campo', nome: 'Contratos de terceiros', C: Terceiros, perfis: ['diretor', 'engenheiro', 'controller', 'financeiro'] },
  { id: 'outros', grupo: 'Campo', nome: 'Terceiros, caixa e ajustes', C: OutrosCustos, perfis: ['diretor', 'engenheiro', 'controller', 'adm'] },
  { id: 'colaboradores', grupo: 'Pessoal', nome: 'Colaboradores e admissão', C: Colaboradores, perfis: ['diretor', 'dp', 'adm', 'engenheiro'] },
  { id: 'ponto', grupo: 'Pessoal', nome: 'Ponto diário', C: Ponto, perfis: ['diretor', 'dp', 'adm', 'engenheiro'] },
  { id: 'alimentacao', grupo: 'Pessoal', nome: 'Alimentação', C: Alimentacao, perfis: ['diretor', 'dp', 'adm', 'engenheiro', 'controller'] },
  { id: 'folha', grupo: 'Pessoal', nome: 'Folha de pagamento', C: Folha, perfis: ['diretor', 'dp'] },
  { id: 'eventos', grupo: 'Pessoal', nome: 'Férias, 13º e rescisão', C: Eventos, perfis: ['diretor', 'dp', 'financeiro'] },
  { id: 'dgp', grupo: 'Pessoal', nome: 'DGP (ajustes de folha)', C: Dgp, perfis: ['diretor', 'dp', 'adm', 'engenheiro', 'financeiro'] },
  { id: 'medicoes', grupo: 'Gestão', nome: 'Medição do cliente', C: Medicoes, perfis: ['diretor', 'engenheiro', 'controller', 'financeiro'] },
  { id: 'fechamento', grupo: 'Gestão', nome: 'Fechamento mensal (RD)', C: Fechamento, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'relatorios', grupo: 'Gestão', nome: 'Relatórios e painéis', C: Relatorios, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'projecao', grupo: 'Gestão', nome: 'Projeção anual', C: Projecao, perfis: ['diretor', 'engenheiro', 'controller'] },
  { id: 'financeiro', grupo: 'Gestão', nome: 'Financeiro', C: Financeiro, perfis: ['diretor', 'financeiro'] },
  { id: 'impostos', grupo: 'Gestão', nome: 'Impostos', C: Impostos, perfis: ['diretor', 'financeiro'] },
  { id: 'contabil', grupo: 'Gestão', nome: 'Contábil', C: Contabil, perfis: ['diretor', 'financeiro'] },
  { id: 'inicio', grupo: 'Sistema', nome: 'Primeiros passos', C: Inicio, perfis: ['diretor'] },
  { id: 'cadastros', grupo: 'Sistema', nome: 'Cadastros', C: Cadastros, perfis: null },
  { id: 'usuarios', grupo: 'Sistema', nome: 'Usuários e acessos', C: Usuarios, perfis: ['diretor'] },
  { id: 'regras', grupo: 'Sistema', nome: 'Regras da empresa', C: Regras, perfis: ['diretor', 'engenheiro', 'controller', 'dp', 'financeiro'] },
  { id: 'microsoft', grupo: 'Sistema', nome: 'Microsoft 365', C: Microsoft, perfis: null },
  { id: 'auditoria', grupo: 'Sistema', nome: 'Auditoria', C: Auditoria, perfis: ['diretor', 'engenheiro'] },
  // só o superadministrador vê: liga e desliga as ferramentas da plataforma para a empresa (lib/ferramentas)
  { id: 'controle', grupo: 'Sistema', nome: 'Painel de controle', C: PainelControle, perfis: ['diretor'], soSuper: true },
]

// Ambiente visual: cada tela tem a sua foto de obra no alto, com uma frase do que a tela faz. Telas vizinhas no menu não repetem a imagem;
// o ambiente do grupo vale para uma tela nova que ainda não tenha foto. As fotos ficam em src/assets/ambientes e as regras no fim do styles.css
const AMBIENTE = { Obra: 'obra', Campo: 'producao', Pessoal: 'operarios', 'Gestão': 'dia', Sistema: 'asfalto' }
const AMBIENTE_DA_TELA = {
  painel: 'obra', contrato: 'estrutura', planejamento: 'horizonte',
  producao: 'producao', resumo: 'dia', fichas: 'acabadora', campo: 'equipe', equipamentos: 'equipamentos', requisicoes: 'rolo-dia', integracoes: 'carga', compras: 'rolo', estoque: 'pista', terceiros: 'andaime', outros: 'dia',
  colaboradores: 'operarios', ponto: 'ponto', alimentacao: 'andaime', folha: 'grua', eventos: 'guindaste', dgp: 'equipe',
  medicoes: 'engenheiros', fechamento: 'dia', relatorios: 'guindaste', projecao: 'horizonte', financeiro: 'cidade', impostos: 'estrutura', contabil: 'grua',
  inicio: 'asfalto', cadastros: 'estrutura', usuarios: 'engenheiros', regras: 'cidade', microsoft: 'horizonte', auditoria: 'guindaste', controle: 'estrutura',
}
export const FRASES = {
  painel: 'Resultado, pendências e situação da obra num só lugar', contrato: 'Itens do contrato, revisões e saldo a executar', planejamento: 'Metas e custos previstos do ano, serviço a serviço',
  producao: 'O que foi executado na pista, dia a dia', resumo: 'O dia da obra: condição, horas, produção e ocorrências', fichas: 'As fichas de campo do apontador, conferidas antes de valer',
  campo: 'Lançamentos pelo celular, mesmo sem sinal', equipamentos: 'Frota, horas apontadas, checklists e diesel', requisicoes: 'Pedidos da obra, da solicitação à aprovação',
  integracoes: 'O que chega da bomba e da balança, pronto para conferir', compras: 'Ordens de compra e notas fiscais', estoque: 'Entradas por ticket, saldos e transferências',
  terceiros: 'Contratos, medições e assinatura dos terceiros', outros: 'Custos de terceiros, caixa da obra e ajustes',
  colaboradores: 'Quadro da obra, admissão e documentos', ponto: 'Presença, horas e ocorrências de cada dia', alimentacao: 'Refeições fornecidas, conferidas por fornecedor',
  folha: 'Cálculo do mês, encargos e guias', eventos: 'Férias, 13º salário e rescisões', dgp: 'Ajustes de folha pedidos pela obra',
  medicoes: 'O que a obra mede e fatura ao cliente', fechamento: 'O resultado do mês por centro de custo', relatorios: 'Produção, equipamentos, avanço físico e divergências',
  projecao: 'Para onde o ano caminha: faturamento, custo e resultado', financeiro: 'Contas a pagar e a receber, bancos e conciliação', impostos: 'Apuração por regime e guias', contabil: 'Lançamentos, plano de contas e exportação',
  inicio: 'O caminho para começar a usar, passo a passo', cadastros: 'Obras, fornecedores, insumos e tabelas de apoio', usuarios: 'Quem acessa, em qual setor e em quais obras',
  regras: 'As regras da empresa, ajustáveis sem programação', microsoft: 'OneDrive, Excel, Outlook, Teams e tarefas ligados à plataforma', auditoria: 'Quem fez o quê, e quando',
  controle: 'O que fica ligado e desligado na plataforma para a empresa',
}

const ICONES = {
  painel: 'M3 3h7v9H3zM14 3h7v5h-7zM14 12h7v9h-7zM3 16h7v5H3z',
  contrato: 'M6 2h9l5 5v15H6zM14 2v6h6M9 13h8M9 17h8',
  planejamento: 'M3 5h18v16H3zM3 10h18M8 3v4M16 3v4M7 14h5M10 17h7',
  producao: 'M5 21L9 3M19 21L15 3M12 5v3M12 11v3M12 17v3',
  resumo: 'M5 4h14v17H5zM9 2v4M15 2v4M8 11h8M8 15h5',
  requisicoes: 'M6 2h9l4 4v16H6zM14 2v5h5M9 12h7M9 16h4M9 8h2',
  alimentacao: 'M7 2v8M4 2v5a3 3 0 0 0 6 0V2M7 10v12M17 2c-2 2-3 5-3 8h3zM17 10v12',
  equipamentos: 'M2 7h11v9H2zM13 10h4l4 3v3h-8zM6 19a2 2 0 100-4 2 2 0 000 4zM17 19a2 2 0 100-4 2 2 0 000 4z',
  compras: 'M5 2h14v20l-3-2-2 2-2-2-2 2-2-2-3 2zM9 8h6M9 12h6',
  terceiros: 'M4 4h11l5 5v11H4zM15 4v5h5M8 13h8M8 17h5',
  outros: 'M9 11a4 4 0 100-8 4 4 0 000 8zM2 21v-1a6 6 0 0114 0v1M17 4a4 4 0 010 7M22 21v-1a6 6 0 00-4-5.6',
  medicoes: 'M3 17L17 3l4 4L7 21zM7 13l2 2M10 10l2 2M13 7l2 2',
  fechamento: 'M4 20V10M10 20V4M16 20v-7M22 20H2',
  projecao: 'M3 17l6-6 4 4 8-8M15 7h6v6',
  relatorios: 'M3 3v18h18M7 15v2M11 11v6M15 13v4M19 7v10',
  cadastros: 'M12 2l9 5-9 5-9-5zM3 12l9 5 9-5M3 17l9 5 9-5',
  usuarios: 'M12 2l8 3v6c0 5-3.5 9-8 11-4.5-2-8-6-8-11V5zM9 12l2 2 4-4',
  colaboradores: 'M9 11a4 4 0 100-8 4 4 0 000 8zM2 21v-1a6 6 0 0114 0v1M19 8v6M16 11h6',
  ponto: 'M12 22a9 9 0 100-18 9 9 0 000 18zM12 8v5l3 2M9 2h6',
  folha: 'M3 6h18v12H3zM12 15a3 3 0 100-6 3 3 0 000 6zM6 9v.01M18 15v.01',
  eventos: 'M3 6h18v15H3zM3 11h18M8 3v5M16 3v5M9 16l2 2 4-4',
  fichas: 'M8 4h8v3H8zM6 5H5v16h14V5h-1M9 12h6M9 16h6',
  estoque: 'M3 8l9-5 9 5v8l-9 5-9-5zM3 8l9 5 9-5M12 13v8',
  financeiro: 'M12 2v20M17 6.5c-1-1.5-2.8-2.5-5-2.5-3 0-5 1.6-5 4s2 3.4 5 4 5 1.6 5 4-2 4-5 4c-2.4 0-4.2-1-5.2-2.6',
  impostos: 'M5 21V3h14v18l-3.5-2-3.5 2-3.5-2zM9 15l6-6M9.5 9.5v.01M14.5 14.5v.01',
  contabil: 'M4 3h13l3 3v15H4zM8 8h8M8 12h8M8 16h5M12 3v0',
  dgp: 'M4 12a8 8 0 0114-5.3L20 9M20 4v5h-5M20 12a8 8 0 01-14 5.3L4 15M4 20v-5h5',
  auditoria: 'M12 22a10 10 0 100-20 10 10 0 000 20zM12 6v6l4 2',
  controle: 'M8 7h8a5 5 0 010 10H8A5 5 0 018 7zM16 15a3 3 0 100-6 3 3 0 000 6z',
  regras: 'M4 6h9M17 6h3M4 12h3M11 12h9M4 18h11M19 18h1M15 4v4M9 10v4M17 16v4',
  microsoft: 'M4 4h7v7H4zM13 4h7v7h-7zM4 13h7v7H4zM13 13h7v7h-7z',
  inicio: 'M5 21V4M5 4h11l-2 4 2 4H5M9 21H3',
  campo: 'M8 2h8a1 1 0 011 1v18a1 1 0 01-1 1H8a1 1 0 01-1-1V3a1 1 0 011-1zM11 19h2M12 6v7M9.5 10.5L12 13l2.5-2.5',
  integracoes: 'M9 2v5M15 2v5M7 7h10v4a5 5 0 01-10 0zM12 16v6',
}
export const Icone = ({ id }) => <svg className="icone" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={ICONES[id]} /></svg>
// marca do sistema: uma pista em perspectiva, com a faixa central
export const Marca = ({ sub = 'DAS Engenharia' }) => <div className="marca"><span className="marca-selo" aria-hidden="true"><svg viewBox="0 0 32 32"><path d="M11.5 4h9l7 24h-23z" fill="currentColor" opacity=".92" /><path d="M16 6.5v3.2M16 13v4M16 20.5v5" stroke="#f2a900" strokeWidth="2.2" strokeLinecap="round" /></svg></span><div><b>EAR</b><small>{sub}</small></div></div>

function useOnline() {
  const [on, setOn] = useState(navigator.onLine)
  useEffect(() => { const a = () => setOn(true), b = () => setOn(false); window.addEventListener('online', a); window.addEventListener('offline', b)
    return () => { window.removeEventListener('online', a); window.removeEventListener('offline', b) } }, [])
  return on
}

// avisos para quem precisa agir: compra a aprovar, checklist contestado, admissão enviada ou finalizada
function Sino({ eu }) {
  const [lista, setLista] = useState([]); const [aberto, setAberto] = useState(false)
  const carregar = () => sb.from('notificacoes').select('*').order('criado_em', { ascending: false }).limit(30).then((r) => r.data && setLista(r.data))
  useEffect(() => { carregar(); const t = setInterval(carregar, 60000); return () => clearInterval(t) }, [])
  // aviso que leva a uma tela desligada no painel de controle não aparece para a empresa
  const visiveis = lista.filter((n) => !n.tela || telaLigada(n.tela))
  const novas = visiveis.filter((n) => !(n.lida_por || []).includes(eu.user_id))
  const ler = async (n) => { if (n) { setAberto(false); if (n.tela) window.location.hash = n.tela } await sb.rpc('notif_ler', { p_id: n ? n.id : null }); carregar() }
  return (
    <div className="sino">
      <button className="sec" onClick={() => setAberto(!aberto)} aria-label={`Avisos: ${novas.length} não lido(s)`} title="Avisos"><svg className="icone" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M6 9a6 6 0 0 1 12 0c0 6 2 7 2 7H4s2-1 2-7M10 20a2 2 0 0 0 4 0" /></svg>{novas.length > 0 && <b>{novas.length}</b>}</button>
      {aberto && <div className="sino-lista" role="dialog" aria-label="Avisos">
        <div className="sino-topo"><b>Avisos</b>{novas.length > 0 && <button className="link" onClick={() => ler(null)}>Marcar todos como lidos</button>}</div>
        {visiveis.map((n) => <button key={n.id} className={'sino-item' + (novas.includes(n) ? ' novo' : '')} onClick={() => ler(n)}><b>{n.titulo}</b>{n.corpo && <span>{n.corpo}</span>}<small>{new Date(n.criado_em).toLocaleString('pt-BR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })}</small></button>)}
        {!visiveis.length && <p className="nota" style={{ padding: 14 }}>Nenhum aviso.</p>}
      </div>}
    </div>
  )
}

function Login() {
  const [conv] = useState(conviteDoLink); const [convite, setConvite] = useState(null)
  const [modo, setModo] = useState(conv ? 'criar' : 'entrar')
  const [email, setEmail] = useState(''); const [senha, setSenha] = useState(''); const [nome, setNome] = useState('')
  const [erro, setErro] = useState(erroDaEntradaExterna); const [aviso, setAviso] = useState(null); const [ocupado, setOcupado] = useState(false)
  const [comMicrosoft, setComMicrosoft] = useState(false)
  useEffect(() => { entradaMicrosoft().then(setComMicrosoft)
    if (erroDaEntradaExterna) window.history.replaceState(null, '', window.location.pathname) }, [])
  const entrarComMicrosoft = async () => {
    setErro(null); setAviso(null); setOcupado(true)
    const { error } = await sb.auth.signInWithOAuth({ provider: 'azure', options: { scopes: 'email', redirectTo: window.location.origin } }).catch((e) => ({ error: e }))
    if (error) { setErro(semRede(error) ? 'Sem internet. A entrada com a conta Microsoft precisa de conexão.' : 'Não foi possível abrir a entrada com a Microsoft: ' + error.message); setOcupado(false) }
  }
  // o convite diz para qual e-mail e setor é o link; inválido (usado, cancelado ou vencido), a conta nasce como qualquer outra
  useEffect(() => { if (!conv) return
    sb.rpc('convite_ver', { p_token: conv }).then((r) => { const d = r.data?.valido ? r.data : { valido: false }; setConvite(d); if (d.valido) { setEmail(d.email); if (d.nome) setNome(d.nome) } }, () => setConvite({ valido: false })) }, [])
  const comConvite = !!(conv && convite?.valido)
  const enviar = async (e) => {
    e.preventDefault(); setErro(null); setAviso(null); setOcupado(true)
    try {
      if (modo === 'esqueci') {
        const { error } = await sb.auth.resetPasswordForEmail(email, { redirectTo: window.location.origin })
        if (error) throw new Error(/rate limit|security purposes/i.test(error.message) ? 'Aguarde um minuto antes de pedir outro e-mail.' : error.message)
        setAviso('Se este e-mail tiver conta, enviamos um link para criar uma nova senha. Abra-o neste aparelho.'); setModo('entrar')
      } else if (modo === 'entrar') {
        const { error } = await sb.auth.signInWithPassword({ email, password: senha })
        if (error) throw new Error(error.message === 'Invalid login credentials' ? 'E-mail ou senha incorretos.'
          : error.message === 'Email not confirmed' ? 'Confirme o seu e-mail pelo link enviado antes de entrar.' : error.message)
      } else {
        const fraca = senhaFraca(senha); if (fraca) throw new Error(fraca)
        const { data, error } = await sb.auth.signUp({ email, password: senha, options: { data: comConvite ? { nome, convite: conv } : { nome }, emailRedirectTo: window.location.origin } })
        if (error) throw new Error(error.message)
        if (conv) window.history.replaceState(null, '', window.location.pathname)
        if (!data.session) { setAviso('Conta criada. Confirme pelo link enviado ao seu e-mail e depois entre.' + (comConvite ? ' O seu acesso já está definido pelo convite.' : '')); setModo('entrar') }
      }
    } catch (x) { setErro(semRede(x) ? 'Sem internet. Para entrar neste aparelho pela primeira vez é preciso conexão; depois disso os lançamentos de campo funcionam sem internet.' : x.message) } finally { setOcupado(false) }
  }
  return (
    <div className="login entrada">
      <section className="entrada-foto">
        <Marca />
        <div className="entrada-chamada">
          <p className="amb-linha"><b>Gestão de obras rodoviárias</b></p>
          <h2>Do planejamento ao fechamento, a obra inteira num sistema só.</h2>
          <ul><li>Obra</li><li>Campo</li><li>Pessoal</li><li>Gestão</li></ul>
        </div>
      </section>
      <form onSubmit={enviar} className="cartao">
        <Marca />
        <div className="faixa" />
        <h1>{modo === 'entrar' ? 'Entrar' : modo === 'esqueci' ? 'Esqueci a senha' : 'Criar conta'}</h1>
        {modo !== 'esqueci' && <p className="sub">{modo === 'entrar' ? 'Acesse com o e-mail e a senha da sua conta.' : 'Crie a sua conta para acessar a plataforma.'}</p>}
        {modo === 'criar' && conv && (!convite ? <p className="nota">Conferindo o convite…</p>
          : convite.valido ? <div className="aviso">Convite para <b>{SETORES[convite.perfil]?.nome || PERFIS[convite.perfil]}</b>. Crie a sua senha para entrar: a conta precisa ser do e-mail <b>{convite.email}</b>.</div>
            : <div className="erro">Este link de convite não vale mais (já foi usado, foi cancelado ou venceu). Peça um novo a quem enviou; se criar a conta assim mesmo, ela fica aguardando liberação.</div>)}
        {modo === 'criar' && <label><span>Nome</span><input value={nome} onChange={(e) => setNome(e.target.value)} required /></label>}
        <label><span>E-mail</span><input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="username" readOnly={modo === 'criar' && comConvite} /></label>
        {modo !== 'esqueci' && <label><span>Senha</span><input type="password" value={senha} onChange={(e) => setSenha(e.target.value)} required minLength={modo === 'criar' ? 10 : 1}
          autoComplete={modo === 'entrar' ? 'current-password' : 'new-password'} /></label>}
        {modo === 'esqueci' && <p className="nota">Informe o e-mail da sua conta. Você recebe um link para criar uma nova senha.</p>}
        <Erro msg={erro} />{aviso && <div className="aviso">{aviso}</div>}
        <button disabled={ocupado}>{ocupado ? 'Aguarde…' : modo === 'entrar' ? 'Entrar' : modo === 'esqueci' ? 'Enviar o link' : 'Criar conta'}</button>
        {modo === 'entrar' && comMicrosoft && <><div className="entrada-ou"><span>ou</span></div>
          <button type="button" className="sec entrada-ms" onClick={entrarComMicrosoft} disabled={ocupado}><IconeMicrosoft />Entrar com Microsoft</button></>}
        {modo === 'entrar' && <button type="button" className="link" onClick={() => { setModo('esqueci'); setErro(null); setAviso(null) }}>Esqueci a senha</button>}
        <button type="button" className="link" onClick={() => { setModo(modo === 'entrar' ? 'criar' : 'entrar'); setErro(null) }}>
          {modo === 'entrar' ? 'Primeiro acesso? Criar conta' : modo === 'esqueci' ? 'Voltar para a entrada' : 'Já tenho conta'}
        </button>
        <small>{modo === 'criar' && comConvite ? 'Com o convite, a conta já entra com o setor e as obras definidos por quem enviou o link.' : 'Contas novas ficam aguardando até a presidência ou a diretoria liberar o setor e as obras.'}</small>
      </form>
    </div>
  )
}

function Liberar({ ok }) { useEffect(() => { ok() }, []); return <div className="login"><Carregando /></div> }

export default function App() {
  const [sessao, setSessao] = useState(undefined)
  useEffect(() => vigiarListasVazias(), [])
  const [app, setApp] = useState(null)
  const [erro, setErro] = useState(null)
  const [tela, setTela] = useState(() => (conviteDoLink() ? 'painel' : location.hash.slice(1) || 'painel'))
  const [obraId, setObraId] = useState(() => localStorage.getItem('obra') || '')
  const [menu, setMenu] = useState(false); const [seg, setSeg] = useState(false)
  const online = useOnline(); const [passou2, setPassou2] = useState(false); const [redefinir, setRedefinir] = useState(veioRedefinir)
  // uso sem internet: cadastros copiados para o aparelho e quantos lançamentos esperam envio
  const [pacote, setPacote] = useState(null); const [naFila, setNaFila] = useState(0); const foiOffline = useRef(false)
  // painel de controle: o superadministrador pode pedir para ver a plataforma como a empresa vê (vale nesta aba do navegador)
  const [comoEmpresa, setComoEmpresa] = useState(() => { try { return sessionStorage.getItem('ear-como-empresa') === '1' } catch { return false } })
  const conferidoEm = useRef(0)

  useEffect(() => {
    if (!configurado) return
    if (modoTeste) { setSessao({ teste: true }); return }
    // sem internet o login anterior não pode ser renovado: vale a sessão guardada no aparelho, só para os lançamentos de campo
    const guardada = () => { const u = usuarioGuardado(); return u ? { user: u, guardada: true } : null }
    sb.auth.getSession().then(({ data }) => setSessao(data.session || guardada()), () => setSessao(guardada()))
    const { data: sub } = sb.auth.onAuthStateChange((e, s) => { if (e === 'PASSWORD_RECOVERY') setRedefinir(true); setSessao(s || (e === 'SIGNED_OUT' ? null : guardada())) })
    return () => sub.subscription.unsubscribe()
  }, [])
  useEffect(() => { const f = () => setTela(location.hash.slice(1) || 'painel'); window.addEventListener('hashchange', f); return () => window.removeEventListener('hashchange', f) }, [])
  // somente consulta: a página inteira (inclusive as janelas abertas fora da área das telas) esconde o que lança, altera,
  // exclui ou envia arquivo — tudo o que leva a marca data-grava; ver styles.css. Quem recusa a gravação é o banco.
  // Ao criar um botão, ligação ou rótulo que grava, ponha data-grava; em campo de lançamento fora de <form>, data-edita.
  const soConsulta = !!app?.eu?.somente_consulta && !app?.eu?.super
  useEffect(() => { const raiz = document.documentElement; raiz.classList.toggle('so-consulta', soConsulta); if (!soConsulta) return
    // ficam desativados, com o valor à vista: os campos marcados com data-edita (os que gravam sozinhos e os dos formulários
    // abertos na tela), os envios de arquivo e todos os campos de um <form> que tenha botão de gravar (data-grava).
    // Vale também para o que entrar na tela depois e para o que a própria tela reativar. Filtros e períodos não levam marca.
    const desativa = (c) => { c.disabled = true }
    const travar = () => { document.querySelectorAll('[data-edita]:not(:disabled), input[type="file"]:not(:disabled)').forEach(desativa)
      document.querySelectorAll('form').forEach((f) => f.querySelector('[data-grava]') && f.querySelectorAll('input:not(:disabled), select:not(:disabled), textarea:not(:disabled)').forEach(desativa)) }
    const olho = new MutationObserver(travar); travar(); olho.observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['disabled'] })
    return () => { olho.disconnect(); raiz.classList.remove('so-consulta') } }, [soConsulta])

  const carregar = async () => {
    try {
      const perfis = await q(sb.from('perfis').select('*'))
      let eu
      if (modoTeste) { const p = await q(sb.rpc('meu_perfil')); eu = perfis.find((x) => x.user_id === idTeste) || perfis.find((x) => x.perfil === p) || { perfil: p, nome: 'Teste' } }
      else eu = perfis.find((p) => p.user_id === sessao.user.id) || { perfil: 'pendente', nome: '' }
      // o apontador recebe só o que a ficha de campo precisa (sem valores de contrato, preços ou dados de fornecedor)
      const campo = eu.perfil === 'apontador' ? await q(sb.rpc('campo_contexto')) : null
      const [obras, servicos, ccs] = campo ? [campo.obras || [], campo.servicos || [], []] : await Promise.all([
        q(sb.from('obras').select('*').order('codigo')), q(sb.from('servicos').select('*').order('ordem')), q(sb.from('centros_custo').select('*').order('ordem')),
      ])
      // regras configuráveis da empresa e nível de autenticação da sessão (segunda etapa)
      const regras = await sb.from('regras').select('chave, obra_id, valor').then((r) => r.data || [])
      // painel de controle: o que o superadministrador desligou para a empresa (só as chaves; ver lib/ferramentas)
      const desligadas = await q(sb.rpc('controle_desligadas')); conferidoEm.current = Date.now()
      const aal = modoTeste ? 'aal2' : await sb.auth.mfa.getAuthenticatorAssuranceLevel().then((r) => r.data?.currentLevel || 'aal1', () => 'aal1')
      const novo = { eu, obras, servicos, ccs, regras, aal, campo, desligadas: desligadas || [], offline: false }
      setApp(novo); setErro(null)
      if (foiOffline.current) { foiOffline.current = false; setPassou2(false) }   // voltou a internet: a verificação em duas etapas é conferida de novo
      if (eu.user_id) { localStorage.setItem('ear-usuario', eu.user_id); if (temCampo(eu.perfil)) montarPacote(novo).then(setPacote, () => lerPacote(eu.user_id).then(setPacote)) }
      // diretor com pasta de backup vinculada neste computador: a cópia do dia roda sozinha, sem travar a tela
      if (eu?.perfil === 'diretor' && !eu.somente_consulta && !modoTeste && (eu.super || !(desligadas || []).includes('recurso:backup_computador'))) setTimeout(() => import('./lib/backupLocal').then((m) => m.backupAutomatico(avisar)), 8000)
    } catch (e) {
      // sem conexão: abre com os cadastros guardados no aparelho, só com os lançamentos de campo
      const uid = modoTeste ? localStorage.getItem('ear-usuario') : sessao?.user?.id
      const pc = semRede(e) && uid ? await lerPacote(uid) : null
      if (pc) { foiOffline.current = true; setPacote(pc); setApp({ eu: pc.eu, obras: pc.obras || [], servicos: pc.servicos || [], ccs: pc.ccs || [], regras: pc.regras || [], aal: 'aal1', campo: pc.campo, desligadas: pc.desligadas || [], offline: true }); setErro(null) }
      else setErro(e.message)
    }
  }
  useEffect(() => { if (sessao) carregar(); else { setApp(null); setPacote(null); setPassou2(false) } /* eslint-disable-next-line */ }, [sessao?.user?.id, sessao?.teste])

  // em modo sem internet: quando a conexão volta, recarrega o sistema completo (sem derrubar um formulário aberto)
  useEffect(() => { if (!app?.offline) return
    const voltar = () => { if (navigator.onLine && !document.querySelector('.modal')) carregar() }
    const t = setInterval(voltar, 15000); window.addEventListener('online', voltar)
    return () => { clearInterval(t); window.removeEventListener('online', voltar) } /* eslint-disable-next-line */ }, [app?.offline])
  // painel de controle: o que foi ligado ou desligado chega às sessões já abertas quando a pessoa troca de tela ou volta
  // para a janela (no máximo uma consulta por minuto)
  const carregado = !!app && !app.offline
  useEffect(() => { if (!carregado) return
    const conferir = () => { if (!navigator.onLine || Date.now() - conferidoEm.current < 60000) return
      conferidoEm.current = Date.now()
      sb.rpc('controle_desligadas').then((r) => { if (r.error || !Array.isArray(r.data)) return
        setApp((a) => (a && !a.offline && (a.desligadas || []).join() !== r.data.join() ? { ...a, desligadas: r.data } : a)) }, () => null) }
    window.addEventListener('hashchange', conferir); window.addEventListener('focus', conferir)
    return () => { window.removeEventListener('hashchange', conferir); window.removeEventListener('focus', conferir) } }, [carregado])
  // envia sozinho o que foi lançado sem internet: ao abrir, quando a conexão volta e a cada minuto enquanto houver pendência
  const uid = app?.eu?.user_id; const usaCampo = !!uid && temCampo(app.eu.perfil)
  useEffect(() => { if (!usaCampo) return
    const contar = () => pendentes(uid).then((l) => setNaFila(l.length), () => null)
    const rodar = async () => { if (!navigator.onLine || !(await pendentes(uid).catch(() => [])).some((x) => x.situacao === 'pendente')) return
      const r = await sincronizar(uid, { comErros: false }).catch(() => null); if (!r || r.avisado) return; r.avisado = true
      if (r.enviados) avisar(`${r.enviados} lançamento(s) feito(s) sem internet ${r.enviados > 1 ? 'foram enviados' : 'foi enviado'} ao sistema.`, 'ok')
      if (r.falhas) avisar(`${r.falhas} lançamento(s) não ${r.falhas > 1 ? 'foram aceitos' : 'foi aceito'} pelo sistema. Veja o motivo em “Campo sem internet”.`, 'alerta') }
    contar(); rodar(); const t = setInterval(rodar, 60000); window.addEventListener('online', rodar); const tirar = aoMudarFila(contar)
    return () => { clearInterval(t); window.removeEventListener('online', rodar); tirar() } }, [uid, usaCampo])

  // página pública do dono do equipamento: abre pelo link, sem login
  if (configurado && tela.startsWith('validar/')) return <Validar token={tela.slice(8)} />
  if (configurado && tela.startsWith('assinar/')) return <AssinarMedicao token={tela.slice(8)} />
  if (!configurado) return <div className="login"><div className="cartao"><Marca /><Erro msg="Aplicação sem conexão configurada com o banco de dados (variáveis VITE_SUPABASE_URL e VITE_SUPABASE_KEY)." /></div></div>
  if (sessao === undefined) return <div className="login"><Carregando /></div>
  if (!sessao) return <Login />
  if (!modoTeste && !passou2 && online && !app?.offline) return <PortaDuasEtapas key={sessao.user.id} marca={<Marca />}><Liberar ok={() => setPassou2(true)} /></PortaDuasEtapas>
  // chegou pelo link do e-mail: antes de qualquer tela, define a nova senha
  if (redefinir) return (
    <div className="login"><div className="cartao">
      <Marca /><div className="faixa" />
      <h1>Nova senha</h1><p className="sub">Defina a nova senha da sua conta para continuar.</p>
      <NovaSenha aoGravar={() => { setRedefinir(false); window.location.hash = 'painel' }} />
      <button className="link" onClick={() => { setRedefinir(false); sb.auth.signOut() }}>Sair sem trocar</button>
      <Avisos />
    </div></div>
  )
  if (erro) return <div className="login"><div className="cartao"><Marca /><Erro msg={/Failed to fetch|NetworkError|Load failed/i.test(erro) ? 'Sem conexão com o servidor. Verifique a internet.' : erro} />
    <button onClick={() => { setErro(null); carregar() }}>Tentar de novo</button><button className="link" onClick={() => sb.auth.signOut()}>Sair</button></div></div>
  if (!app) return <div className="login"><Carregando /></div>

  const sair = async () => {
    if (naFila && !(await confirmar(`Há ${naFila} lançamento(s) guardado(s) neste aparelho que ainda não ${naFila > 1 ? 'foram enviados' : 'foi enviado'}. Eles continuam guardados e serão enviados quando você entrar de novo com internet.`, { titulo: 'Sair com lançamentos pendentes', ok: 'Sair mesmo assim' }))) return
    if (app?.eu?.user_id) apagarPacote(app.eu.user_id)
    await sairDaMicrosoft(lerConfig((app?.regras || []).find((x) => x.chave === 'microsoft' && x.obra_id == null)?.valor))
    const r = await sb.auth.signOut().catch((e) => ({ error: e }))
    // sem internet o servidor não confirma a saída: apaga a sessão guardada no aparelho
    if (r?.error) { Object.keys(localStorage).filter((k) => /^sb-.*-auth-token/.test(k)).forEach((k) => localStorage.removeItem(k)); setSessao(null) } }
  if (app.eu.perfil === 'pendente') return (
    <div className="login"><div className="cartao">
      <Marca /><div className="faixa" />
      <h1>Acesso pendente</h1>
      <p>A sua conta foi criada e quem tem acesso total (presidência ou diretoria) já foi avisado. O acesso abre assim que o seu setor e as suas obras forem definidos em “Usuários e acessos”.</p>
      <button onClick={carregar}>Verificar de novo</button><button className="link" onClick={sair}>Sair</button>
    </div></div>
  )

  const p = app.eu.perfil
  const regraDe = (chave, padrao, obraRef) => { const rs = app.regras || []; const r = rs.find((x) => x.chave === chave && obraRef && x.obra_id === obraRef) || rs.find((x) => x.chave === chave && x.obra_id == null); return r ? r.valor : padrao }
  // perfil com segunda etapa obrigatória e sessão sem ela: o banco não entrega dados; a tela leva a ativar
  if (!app.offline && (regraDe('mfa_perfis', []) || []).includes(p) && app.aal !== 'aal2') return (
    <div className="login"><div className="cartao">
      <Marca /><div className="faixa" />
      <h1>Verificação em duas etapas obrigatória</h1>
      <p>A empresa exige a verificação em duas etapas para o seu perfil. Ative-a com um aplicativo autenticador, saia e entre de novo informando o código.</p>
      <button onClick={() => setSeg(true)}>Ativar a verificação em duas etapas</button><button className="link" onClick={sair}>Sair</button>
      {seg && <DuasEtapas onClose={() => { setSeg(false); carregar() }} />}
    </div></div>
  )
  const veExtra = p === 'controller' && regraDe('controller_ve_pessoal', false, (app.obras.find((o) => o.id === obraId) || app.obras[0])?.id) === true ? ['colaboradores', 'ponto'] : []
  // painel de controle: o que o superadministrador desligou some para as demais contas. Ele próprio continua vendo tudo
  // (com a marca de desligada), a não ser quando pede para ver como a empresa vê
  const souSuper = !!app.eu.super; const verComoEmpresa = souSuper && comoEmpresa
  definirControle(app.desligadas, !souSuper || comoEmpresa)
  const doSetor = app.offline ? TELAS.filter((t) => t.id === 'campo') : p === 'apontador' ? TELAS.filter((t) => ['fichas', 'campo'].includes(t.id))
    : TELAS.filter((t) => (t.soSuper ? souSuper : !t.perfis || t.perfis.includes(p) || veExtra.includes(t.id)))
  const telasDoPerfil = doSetor.filter((t) => t.soSuper || telaLigada(t.id))
  if (!telasDoPerfil.length) return (
    <div className="login"><div className="cartao">
      <Marca /><div className="faixa" />
      <h1>Nenhuma ferramenta ativa para o seu setor</h1>
      <p>{app.offline ? 'Sem internet, só os lançamentos de campo ficam disponíveis, e eles não estão ativos nesta plataforma. Com a conexão de volta, as telas do seu setor reaparecem.'
        : 'As ferramentas do seu setor não estão ativas nesta plataforma no momento. Fale com a presidência ou a diretoria da empresa.'}</p>
      <button onClick={carregar}>Verificar de novo</button><button className="link" onClick={sair}>Sair</button>
    </div></div>
  )
  // telas que quem tem acesso total ocultou desta pessoa (nunca todas: sobra ao menos a primeira do setor)
  const ocultas = app.offline || app.eu.super ? [] : app.eu.telas_ocultas || []
  const telas = telasDoPerfil.some((t) => !ocultas.includes(t.id)) ? telasDoPerfil.filter((t) => !ocultas.includes(t.id)) : telasDoPerfil.slice(0, 1)
  const consulta = !!app.eu.somente_consulta && !app.eu.super
  // sem nenhuma obra, quem tem acesso total cai nos primeiros passos em vez do painel vazio
  const atual = telas.find((t) => t.id === tela) || telas[0]
  // sem obra (nenhuma cadastrada, ou nenhuma liberada para a pessoa) as telas abrem com uma obra em branco: mostram as abas e as
  // ferramentas, e a guarda em lib/sb recusa qualquer gravação nela com a frase abaixo. As telas da empresa seguem normais
  const obraReal = app.obras.find((o) => o.id === obraId) || app.obras[0] || null
  const semObra = !obraReal && !app.offline; const telaDeObra = !['inicio', 'cadastros', 'usuarios', 'auditoria', 'microsoft'].includes(atual.id)
  const obra = obraReal || (semObra ? { id: OBRA_VAZIA, codigo: '(sem obra)', nome: 'nenhuma obra cadastrada', status: 'ativa', vazia: true } : null)
  // cadastro de obras ativo para a empresa? (painel de controle: tela Cadastros e a aba Obras)
  const cadObras = telaLigada('cadastros') && ligada(chaveAba('cadastros', 'obras'))
  definirSemObra(!semObra ? null : p === 'diretor' && !cadObras ? 'Ainda não há obra cadastrada, e o cadastro de obras não está ativo nesta plataforma. Fale com quem implantou a plataforma: os lançamentos são feitos dentro de uma obra.'
    : p === 'diretor' ? 'Ainda não há obra cadastrada. Cadastre a primeira obra (no aviso no alto da tela, ou em Cadastros → Obras) para usar esta função: os lançamentos são feitos dentro de uma obra.'
    : 'Você ainda não tem obra liberada. Peça a quem tem acesso total (presidência ou diretoria) para liberar a sua obra em “Usuários e acessos”; até lá esta função não grava.', telaDeObra)
  const escolherObra = (id) => { setObraId(id); localStorage.setItem('obra', id) }
  // "telas" é o que existe para a empresa (sem o que está desligado); "todasTelas" é a lista completa, para o painel de controle
  const todasTelas = TELAS.filter((t) => !t.soSuper); const temTela = (id) => telas.some((t) => t.id === id)
  const definirComoEmpresa = (v) => { try { v ? sessionStorage.setItem('ear-como-empresa', '1') : sessionStorage.removeItem('ear-como-empresa') } catch { /* sem armazenamento */ } setComoEmpresa(!!v) }
  const ctx = { ...app, perfil: p, obra, telas: todasTelas.filter((t) => telaLigada(t.id)), todasTelas, consulta, eh: (...ps) => ps.includes(p), recarregarApp: carregar, regra: (chave, padrao) => regraDe(chave, padrao, obra?.id),
    comoEmpresa: verComoEmpresa, definirComoEmpresa,
    offline: !!app.offline, pacote, atualizarPacote: () => montarPacote(app).then((x) => { setPacote(x); return x }) }
  const C = atual.C
  // vínculo com a Microsoft 365: o botão aparece quando a empresa configurou e ligou, para quem lança (não para o apontador,
  // nem para quem só consulta) e com internet
  const ms = lerConfig(regraDe('microsoft', null))
  const menuMs = !!ms && ms.ativo && !app.offline && online && !consulta && p !== 'apontador' && telaLigada('microsoft') && SERVICOS_DO_MENU.some((k) => servicoPronto(ms, k))

  const gruposNav = [...new Set(telas.map((t) => t.grupo))]

  return (
    <Ctx.Provider value={ctx}>
      <div className="app" data-amb={AMBIENTE_DA_TELA[atual.id] || AMBIENTE[atual.grupo] || 'obra'}>
        {menu && <div className="veu so-movel" onClick={() => setMenu(false)} />}
        <aside className={menu ? 'aberto' : ''}>
          <Marca />
          <div className="faixa" />
          <nav aria-label="Módulos">
            {gruposNav.map((g) => <div key={g} className="nav-grupo"><h4>{g}</h4>
              {telas.filter((t) => t.grupo === g).map((t) => <a key={t.id} href={'#' + t.id} className={(t.id === atual.id ? 'ativo' : '') + (!t.soSuper && telaDesligadaNoPainel(t.id) ? ' desl' : '')} aria-current={t.id === atual.id ? 'page' : undefined} onClick={() => setMenu(false)}><Icone id={t.id} />{t.nome}
                {!t.soSuper && telaDesligadaNoPainel(t.id) && <i className="nav-desl" title="Desligada para a empresa no painel de controle">desligada</i>}</a>)}</div>)}
          </nav>
          <div className="quem"><span className="avatar">{(app.eu.nome || app.eu.email || '?').slice(0, 1).toUpperCase()}</span>
            <div><b>{app.eu.nome || app.eu.email}</b><span>{app.eu.super ? 'Superadministrador' : app.eu.cargo || PERFIS[p]}{consulta ? ' · somente consulta' : ''}</span></div>
            {!modoTeste && <><button className="link" onClick={() => setSeg(true)} title="Verificação em duas etapas">Segurança</button><button className="link" onClick={sair}>Sair</button></>}</div>
          {seg && <DuasEtapas onClose={() => setSeg(false)} />}
        </aside>
        <main>
          <header>
            <p className="amb-linha"><b>{atual.grupo}</b>{FRASES[atual.id] && <span>{FRASES[atual.id]}</span>}</p>
            <button className="so-movel sec" onClick={() => setMenu(!menu)} aria-label="Menu">☰</button>
            <div className="titulo"><span className="titulo-icone"><Icone id={atual.id} /></span>
              <div><h2>{atual.nome}{!atual.soSuper && telaDesligadaNoPainel(atual.id) && <span className="selo alerta titulo-desl" title="A empresa não vê esta tela: está desligada no painel de controle">desligada para a empresa</span>}</h2>{obraReal && <small>{obra.codigo} · {obra.nome}{obra.cliente ? ' · ' + obra.cliente : ''}</small>}</div></div>
            {ligada('recurso:excel') && <button className="sec excel" title="Baixa em Excel as tabelas que estão na tela (ou na janela aberta), uma aba por tabela"
              onClick={() => { const jan = [...document.querySelectorAll('.modal:not(.dialogo)')].pop(); const nome = `${atual.nome}${obraReal ? ' ' + obra.codigo : ''}`.replace(/[^\wÀ-ú]+/g, '_')
                if (!tabelasParaExcel(jan || document.querySelector('.conteudo'), nome)) avisar('Não há tabela com dados nesta tela para exportar.', 'alerta') }}>Excel</button>}
            {ligada('recurso:pdf') && <button className="sec excel" title="Abre a impressão do navegador com o relatório da tela: escolha “Salvar como PDF” para gerar o arquivo" onClick={() => window.print()}>PDF</button>}
            {menuMs && <MenuMicrosoft cfg={ms} eu={app.eu} tela={atual} obra={obraReal} />}
            {naFila > 0 && temTela('campo') && <a className="fila-selo" href="#campo" title="Lançamentos guardados neste aparelho, aguardando envio">{naFila} a enviar</a>}
            {!app.offline && ligada('recurso:avisos') && <Sino eu={app.eu} />}
            <label className="obra-sel"><span>Obra</span>
              <select value={obraReal?.id || ''} onChange={(e) => escolherObra(e.target.value)}>
                {!app.obras.length && <option value="">{p === 'diretor' ? 'Nenhuma obra cadastrada' : 'Nenhuma obra liberada'}</option>}
                {app.obras.map((o) => <option key={o.id} value={o.id}>{o.codigo} · {o.nome}</option>)}
              </select>
            </label>
          </header>
          {(!online || app.offline) && <div className="offline" role="status">{online ? 'A conexão voltou. O sistema completo é recarregado assim que o formulário aberto for fechado.'
            : usaCampo && temTela('campo') ? <>Sem internet. Use <a href="#campo">Campo sem internet</a>: o que for lançado ali fica guardado neste aparelho e é enviado sozinho quando a conexão voltar. As outras telas precisam de internet.</>
              : 'Sem internet. As telas do seu perfil precisam de conexão: o que for digitado agora não será gravado.'}</div>}
          <div className="conteudo">
            <div className="so-impressao"><b>EAR · DAS Engenharia</b> · {atual.nome}{obraReal ? ` · ${obra.codigo} · ${obra.nome}` : ''} · emitido em {new Date().toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'short' })}</div>
            {verComoEmpresa && <div className="aviso nao-imprime" role="status"><b>Você está vendo a plataforma como a empresa vê.</b> O que está desligado no painel de controle não aparece no menu, nas abas nem nos botões. <button className="link" onClick={() => definirComoEmpresa(false)}>Voltar à visão completa</button></div>}
            {consulta && <div className="aviso nao-imprime" role="status"><b>Acesso somente de consulta.</b> Você vê as informações das telas liberadas, mas não lança nem altera; por isso os botões de lançar, editar e excluir não aparecem e os campos de lançamento ficam travados. Quem define o nível é a presidência ou a diretoria, em “Usuários e acessos”.</div>}
            {semObra && telaDeObra && (p === 'diretor' && cadObras && atual.id === 'painel' ? <><PrimeiraObra tela={atual} />{temTela('inicio') && <Inicio />}</> : <SemObra tela={atual} total={p === 'diretor'} semCadastro={p === 'diretor' && !cadObras} key={atual.id} />)}
            <Limite chave={(obra?.id || '') + atual.id}><C key={(obra?.id || '') + atual.id} /></Limite>
          </div>
        </main>
        <Dialogos />
        <Avisos />
      </div>
    </Ctx.Provider>
  )
}
