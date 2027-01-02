import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Selo, PERFIS, avisar } from '../lib/util'
import { useApp } from '../App'
import { ligada, telaLigada, chaveAba } from '../lib/ferramentas'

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

// Sem nenhuma obra, as telas de obra não têm onde lançar. Em vez de mandar a pessoa procurar o cadastro,
// a própria tela pede os dados mínimos da primeira obra e abre em seguida.
export function PrimeiraObra({ tela, onFechar }) {
  const { recarregarApp } = useApp()
  const [f, setF] = useState({ codigo: '', nome: '', cliente: '', contrato: '' }); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const quem = !tela?.perfis ? 'todos os setores' : ORDEM.filter((p) => tela.perfis.includes(p)).map((p) => SETORES[p].nome).join(', ')
  const salvar = async (e) => { e.preventDefault(); setErr(null); setOcupado(true)
    try {
      await q(sb.from('obras').insert({ codigo: f.codigo.trim(), nome: f.nome.trim(), cliente: f.cliente.trim() || null, contrato: f.contrato.trim() || null }))
      avisar(`Obra ${f.codigo.trim()} cadastrada. As telas já estão abertas para lançamento.`, 'ok'); await recarregarApp()
    } catch (x) { setErr(x.message); setOcupado(false) } }
  const campo = (k, rotulo, req, dica) => <label><span>{rotulo}{req && ' *'}</span><input value={f[k]} required={req} maxLength={k === 'codigo' ? 20 : 120} placeholder={dica} onChange={(e) => setF({ ...f, [k]: e.target.value })} /></label>
  return (
    <section className="bloco primeira-obra">
      <div className="bloco-topo"><h3>Cadastre a primeira obra para {tela?.id === 'painel' ? 'começar a lançar' : `lançar em “${tela?.nome}”`}</h3></div>
      <p className="nota">{tela?.id === 'painel' ? 'As telas já estão abertas no menu, com as abas e as ferramentas de cada setor. Os lançamentos de produção, equipamentos, compras, pessoal e financeiro são feitos dentro de uma obra e passam a gravar assim que ela existir.' : <>Esta tela é alimentada por: <b>{quem}</b>. Os lançamentos são feitos dentro de uma obra.</>} Preencha o mínimo agora; rodovia, trecho, estacas e demais dados podem ser completados depois em Cadastros → Obras.</p>
      <form className="form" onSubmit={salvar}>
        {campo('codigo', 'Código da obra', true, 'Ex.: OB-001')}{campo('nome', 'Nome da obra', true, 'Ex.: Restauração da rodovia…')}
        {campo('cliente', 'Cliente', false, 'Órgão ou empresa contratante')}{campo('contrato', 'Nº do contrato', false, '')}
        <Erro msg={err} />
        <div className="form-acoes">{onFechar && <button type="button" className="sec" onClick={onFechar}>Agora não</button>}{tela?.id !== 'painel' && telaLigada('inicio') && <a className="botao sec" href="#inicio">Ver todos os primeiros passos</a>}<button data-grava type="submit" disabled={ocupado}>{ocupado ? 'Cadastrando…' : 'Cadastrar obra e abrir'}</button></div>
      </form>
    </section>
  )
}

// Faixa no alto das telas de obra enquanto a pessoa não tem obra: a tela abre com as abas e as ferramentas, vazia,
// e a faixa diz por que nada grava ainda. Quem tem acesso total cadastra a primeira obra ali mesmo.
export function SemObra({ tela, total, semCadastro }) {
  const [aberto, setAberto] = useState(false)
  // acesso total, mas o cadastro de obras não está ativo (painel de controle): a primeira obra vem de quem implantou
  if (semCadastro) return <div className="aviso sem-obra" role="status"><span><b>Nenhuma obra cadastrada ainda.</b> “{tela?.nome}” está aberta para você conhecer as abas e as ferramentas; os lançamentos passam a gravar quando a primeira obra for cadastrada por quem implantou a plataforma.</span></div>
  if (!total) return <div className="aviso sem-obra" role="status"><span><b>Nenhuma obra liberada para você ainda.</b> “{tela?.nome}” está aberta para você conhecer as abas e as ferramentas; os lançamentos ficam disponíveis quando quem tem acesso total (presidência ou diretoria) liberar a sua obra em “Usuários e acessos”.</span></div>
  if (aberto) return <PrimeiraObra tela={tela} onFechar={() => setAberto(false)} />
  return <div className="aviso sem-obra" role="status"><span><b>Nenhuma obra cadastrada ainda.</b> “{tela?.nome}” está aberta para você conhecer as abas e as ferramentas; os lançamentos passam a gravar quando a primeira obra existir.</span>
    <button data-grava onClick={() => setAberto(true)}>Cadastrar a primeira obra</button></div>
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
      d: 'Código, nome, cliente, contrato e datas. As telas já abrem sem obra, para consulta; os lançamentos só gravam depois que ela existe.', st: temObra ? `${s.obras} obra${s.obras > 1 ? 's' : ''}` : 'Nenhuma obra ainda' },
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
  ].filter((x) => telaLigada(x.tela) && (!x.aba || ligada(chaveAba(x.tela, x.aba))))   // passo de tela ou aba desligada no painel de controle não aparece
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
