import { sb, q } from '../lib/sb'
import { useDados, Erro, Selo, PERFIS } from '../lib/util'
import { useApp } from '../App'

// Setores da empresa: cada perfil é um setor, e é ele que alimenta as telas liberadas para o perfil
export const SETORES = {
  diretor: { nome: 'Presidência e diretoria', o_que: 'Acesso total: vê e lança em todas as telas, de todas as obras. Libera as pessoas, cria as obras e define as regras da empresa.' },
  engenheiro: { nome: 'Engenharia', o_que: 'Contrato, planejamento, produção, medição e aprovação de compras das obras em que está liberado.' },
  controller: { nome: 'Controladoria da obra', o_que: 'Confere as fichas de campo, lança produção e custos, fecha o mês e acompanha os relatórios da obra.' },
  adm: { nome: 'Administrativo da obra', o_que: 'Compras e notas, estoque, caixa da obra, ponto e alimentação da equipe.' },
  adm_equip: { nome: 'Equipamentos', o_que: 'Checklists, apontamento diário, abastecimentos, requisições de peças e manutenção.' },
  financeiro: { nome: 'Financeiro', o_que: 'Contas a pagar e a receber, bancos, impostos e contábil, de todas as obras.' },
  dp: { nome: 'Departamento pessoal', o_que: 'Admissão, ponto, folha, férias, 13º e rescisão.' },
  apontador: { nome: 'Apontador de campo', o_que: 'Digita as fichas de campo da obra, com ou sem internet. Não vê valores.' },
}
const ORDEM = ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip', 'financeiro', 'dp', 'apontador']
// telas de cada setor, na ordem do menu (perfis: null = todos, menos o apontador, que fica só nas fichas)
export const telasDoSetor = (telas, perfil) => perfil === 'apontador' ? telas.filter((t) => ['fichas', 'campo'].includes(t.id)) : telas.filter((t) => t.id !== 'inicio' && (!t.perfis || t.perfis.includes(perfil)))

export function QuemAlimenta({ contagem }) {
  const { telas } = useApp()
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Quem alimenta cada tela</h3></div>
      <p className="nota">Cada pessoa entra com a própria conta e enxerga só as telas do seu setor, nas obras em que foi liberada. Presidência e diretoria enxergam e lançam em tudo.</p>
      <div className="setores">{ORDEM.map((p) => { const ts = telasDoSetor(telas, p); const n = contagem?.[p] || 0
        return <article key={p} className={'setor' + (p === 'diretor' ? ' total' : '')}>
          <div className="setor-topo"><b>{SETORES[p].nome}</b>{contagem && <Selo tom={n ? 'ok' : 'alerta'}>{n ? `${n} pessoa${n > 1 ? 's' : ''}` : 'ninguém ainda'}</Selo>}</div>
          <p>{SETORES[p].o_que}</p>
          <small>Perfil no sistema: {PERFIS[p]}</small>
          {p === 'diretor' ? <p className="setor-telas"><b>Todas as {ts.length} telas.</b></p> : <p className="setor-telas">{ts.map((t) => t.nome).join(' · ')}</p>}
        </article> })}</div>
    </section>
  )
}

export default function Inicio() {
  const { obras } = useApp()
  const { dados: s, erro } = useDados(() => q(sb.rpc('implantacao_situacao')), [obras.length])
  if (erro) return <Erro msg={erro} />
  if (!s) return <p className="nota">Carregando…</p>
  const temObra = s.obras > 0
  const passos = [
    { t: 'Dados da empresa', quem: 'Presidência e diretoria ou Financeiro', onde: 'Cadastros → Empresa', tela: 'cadastros', aba: 'empresa', ok: !!s.empresa,
      d: 'Razão social e CNPJ que saem nos documentos e nos arquivos gerados.', st: s.empresa ? 'Preenchido' : 'Falta preencher' },
    { t: 'Primeira obra', quem: 'Presidência e diretoria', onde: 'Cadastros → Obras', tela: 'cadastros', aba: 'obras', ok: temObra,
      d: 'Código, nome, cliente, contrato e datas. As demais telas só abrem depois que existe uma obra.', st: temObra ? `${s.obras} obra${s.obras > 1 ? 's' : ''}` : 'Nenhuma obra ainda' },
    { t: 'Pessoas e setores', quem: 'Presidência e diretoria', onde: 'Usuários e acessos', tela: 'usuarios', ok: s.usuarios > 1 && !s.pendentes && !s.sem_obra,
      d: 'Cada pessoa cria a própria conta na tela de entrada. Aqui você define o setor de cada uma e as obras em que ela trabalha.',
      st: `${s.usuarios} com acesso` + (s.pendentes ? ` · ${s.pendentes} aguardando liberação` : '') + (s.sem_obra ? ` · ${s.sem_obra} sem obra liberada` : ''), alerta: s.pendentes > 0 || s.sem_obra > 0 },
    { t: 'Fornecedores, materiais e equipamentos', quem: 'Engenharia, Controladoria, Administrativo e Equipamentos', onde: 'Cadastros → Fornecedores e Insumos · Equipamentos e diesel → Cadastro de frota · Materiais e estoque → depósitos', tela: 'cadastros', aba: 'fornecedores',
      ok: s.fornecedores > 0 && s.insumos > 0 && s.equipamentos > 0, precisaObra: false,
      d: 'Podem ser digitados um a um ou importados de planilha (botão Importar em cada cadastro).', st: `${s.fornecedores} fornecedor(es) · ${s.insumos} insumo(s) · ${s.equipamentos} equipamento(s) · ${s.depositos} depósito(s)` },
    { t: 'Funções e colaboradores', quem: 'Departamento pessoal', onde: 'Cadastros → Funções · Colaboradores e admissão', tela: 'colaboradores', ok: s.funcoes > 0 && s.colaboradores > 0, precisaObra: true,
      d: 'As funções com salário de referência e a ficha de cada colaborador. A folha, o ponto e a alimentação partem daqui.', st: `${s.funcoes} função(ões) · ${s.colaboradores} colaborador(es)` },
    { t: 'Contrato e planejamento da obra', quem: 'Engenharia', onde: 'Contrato e RPFO · Planejamento', tela: 'contrato', ok: s.contratos > 0 && s.planejamentos > 0, precisaObra: true,
      d: 'A planilha do contrato (itens, quantidades e preços) e o planejamento do ano. É contra eles que a produção, a medição e o resultado são comparados.',
      st: `${s.contratos} obra(s) com contrato · ${s.planejamentos} com planejamento` },
    { t: 'Bancos da empresa', quem: 'Financeiro', onde: 'Financeiro → Bancos e conciliação', tela: 'financeiro', ok: s.bancos > 0, precisaObra: true,
      d: 'As contas bancárias por onde a empresa paga e recebe.', st: `${s.bancos} conta(s)` },
    { t: 'Dia a dia', quem: 'Cada setor, nas suas telas', onde: 'Produção, fichas, equipamentos, compras, ponto…', tela: 'painel', ok: s.lancamentos > 0, precisaObra: true,
      d: 'A partir daqui os painéis, os relatórios e o fechamento do mês mostram o que os setores lançarem.', st: s.lancamentos ? `${s.lancamentos} lançamento(s) de campo e compras` : 'Nenhum lançamento ainda' },
  ]
  const feitos = passos.filter((x) => x.ok).length
  const abrir = (x) => { if (x.aba) sessionStorage.setItem('ear-aba-' + x.tela, x.aba); window.location.hash = x.tela }
  return (<>
    <section className="bloco">
      <div className="bloco-topo"><h3>Primeiros passos</h3><Selo tom={feitos === passos.length ? 'ok' : 'alerta'}>{feitos} de {passos.length} concluídos</Selo></div>
      <p className="nota">A plataforma começa vazia: tudo o que aparece nas telas é lançado pelas pessoas da empresa, cada uma no seu setor. Siga a ordem abaixo; cada passo mostra quem faz e onde.</p>
      <ol className="passos">{passos.map((x, i) => { const travado = x.precisaObra && !temObra
        return <li key={x.t} className={x.ok ? 'feito' : travado ? 'travado' : ''}>
          <span className="passo-n" aria-hidden="true">{x.ok ? '✓' : i + 1}</span>
          <div><b>{x.t}</b><p>{x.d}</p><small>Quem faz: {x.quem} · Onde: {x.onde}</small></div>
          <div className="passo-st"><Selo tom={x.ok ? 'ok' : x.alerta ? 'alerta' : undefined}>{x.st}</Selo>
            {travado ? <small>Depende da primeira obra</small> : <button className={x.ok ? 'sec' : ''} onClick={() => abrir(x)}>{x.ok ? 'Abrir' : 'Fazer agora'}</button>}</div>
        </li> })}</ol>
    </section>
    <QuemAlimenta contagem={s.por_perfil} />
  </>)
}
