// Menu "Microsoft" do cabeçalho: leva o que está na tela para a Microsoft 365 de quem está usando.
// Uma conexão só (a conta Microsoft da pessoa) serve a todos os serviços que a empresa ligou em Microsoft 365 → Configuração:
// OneDrive/SharePoint (planilha pronta para o Excel, nova ou a fixa da tela), Outlook (e-mail e calendário), Teams (aviso no canal)
// e tarefas (To Do ou Planner).
// O SDK da Microsoft é baixado quando o menu é aberto pela primeira vez; ver ./ms.js e ./microsoft.js.
import { useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { Modal, avisar, perguntar } from './util'
import { planilhaDaTela, TIPO_XLSX } from './xlsx'
import { sdk, usar, preparar, contaConhecida, aoMudarConta, servicoPronto, registrarEnvio, listaDeEmails, emailValido, limparNome } from './ms'

const doisDigitos = (n) => String(n).padStart(2, '0')
const dia = (d) => `${d.getFullYear()}-${doisDigitos(d.getMonth() + 1)}-${doisDigitos(d.getDate())}`
const proximaHora = () => { const d = new Date(Date.now() + 3600e3); d.setMinutes(0, 0, 0); return `${dia(d)}T${doisDigitos(d.getHours())}:00` }
// só endereço https vira link na tela (o endereço vem da resposta da Microsoft)
const seguro = (u) => (/^https:\/\//i.test(u || '') ? u : '')
const quando = (d) => d.toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' })
const tamanho = (n) => (n >= 1048576 ? (n / 1048576).toFixed(1).replace('.', ',') + ' MB' : Math.max(1, Math.round(n / 1024)) + ' KB')

// janela de pergunta que volta com o que já foi digitado quando algo não confere (em vez de fechar e perder o texto)
async function pedir(titulo, campos, o, validar) {
  let v = null; let erro = null
  for (;;) {
    const r = await perguntar(titulo, campos.map((c) => ({ ...c, def: v ? v[c.k] : c.def })), { ...o, msg: erro ? `${erro} ${o.msg || ''}`.trim() : o.msg })
    if (!r) return null
    erro = validar ? validar(r) : null
    if (!erro) return r
    v = r
  }
}
const conferirEmails = (texto, rotulo, obrigatorio) => { const l = listaDeEmails(texto); const ruim = l.find((e) => !emailValido(e))
  return ruim ? `“${ruim}” não é um e-mail válido (${rotulo}).` : obrigatorio && !l.length ? `Informe ao menos um e-mail (${rotulo}).` : l.length > 50 ? `No máximo 50 endereços (${rotulo}).` : null }

export function IconeMicrosoft() {
  return <svg className="icone" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M3 3h8.4v8.4H3zM12.6 3H21v8.4h-8.4zM3 12.6h8.4V21H3zM12.6 12.6H21V21h-8.4z" /></svg>
}

export default function MenuMicrosoft({ cfg, eu, tela, obra }) {
  const [aberto, setAberto] = useState(false); const [conta, setConta] = useState(() => contaConhecida(eu)); const [ocupado, setOcupado] = useState(null); const [feito, setFeito] = useState(null)
  const raiz = useRef(null)
  useEffect(() => aoMudarConta(setConta), [])
  useEffect(() => { if (!aberto) return
    // com o menu aberto o SDK já desce e a conta é lida, para a janela da Microsoft abrir no próprio clique da pessoa
    preparar(cfg, eu).catch(() => setConta(null))
    const fora = (e) => { if (raiz.current && !raiz.current.contains(e.target)) setAberto(false) }
    const tecla = (e) => e.key === 'Escape' && setAberto(false); const trocouTela = () => setAberto(false)
    document.addEventListener('mousedown', fora); document.addEventListener('touchstart', fora, { passive: true }); window.addEventListener('keydown', tecla); window.addEventListener('hashchange', trocouTela)
    return () => { document.removeEventListener('mousedown', fora); document.removeEventListener('touchstart', fora); window.removeEventListener('keydown', tecla); window.removeEventListener('hashchange', trocouTela) } }, [aberto])

  const onde = obra ? `${obra.codigo} · ${obra.nome}` : 'empresa'
  const origem = `${tela.nome}${obra ? ' · ' + obra.codigo : ''}`
  const pasta = `${obra ? limparNome(obra.codigo) : 'Empresa'}/${limparNome(tela.nome)}`
  // a planilha é a mesma do botão Excel: as tabelas que estão na tela (ou na janela aberta por cima dela)
  const planilha = () => { const jan = [...document.querySelectorAll('.modal:not(.dialogo)')].pop(); const bytes = planilhaDaTela(jan || document.querySelector('.conteudo'))
    return bytes ? { bytes, nome: `${limparNome(tela.nome)}${obra ? ' ' + limparNome(obra.codigo) : ''} ${dia(new Date())}.xlsx`, tipo: TIPO_XLSX } : null }
  const anotar = (e) => registrarEnvio({ obra_id: obra?.id, tela: tela.nome, ...e })

  const ACOES = {
    async onedrive(m) {
      const p = planilha(); if (!p) return avisar('Não há tabela com dados nesta tela para salvar.', 'alerta')
      setOcupado('Salvando a planilha…')
      const r = await m.salvarArquivo(cfg, { ...p, pasta })
      await anotar({ servico: 'onedrive', destino: r.onde, arquivo: r.nome, link: r.link })
      setFeito({ titulo: 'Planilha salva na Microsoft 365', texto: `${r.nome} foi salva em ${r.onde}.`, link: r.link, rotulo: 'Abrir no Excel' })
    },
    // a planilha fixa da tela: mesmo nome e mesmo endereço a cada atualização; as versões anteriores ficam no histórico da Microsoft
    async excel(m) {
      const p = planilha(); if (!p) return avisar('Não há tabela com dados nesta tela para atualizar.', 'alerta')
      const nome = `${limparNome(tela.nome)}${obra ? ' ' + limparNome(obra.codigo) : ''}.xlsx`
      setOcupado('Atualizando a planilha fixa…')
      const r = await m.salvarArquivo(cfg, { ...p, nome, pasta, fixa: true })
      await anotar({ servico: 'excel', destino: r.onde, arquivo: r.nome, link: r.link })
      setFeito({ titulo: 'Planilha fixa atualizada', texto: `${r.nome}, em ${r.onde}, agora tem os dados desta tela em ${quando(new Date())}. O endereço é sempre o mesmo; as versões anteriores ficam no histórico de versões da Microsoft.`, link: r.link, rotulo: 'Abrir no Excel' })
    },
    async tarefas(m, c) {
      const noPlanner = cfg.tarefas === 'planner'; const destino = noPlanner ? `Planner › ${cfg.plano.nome} › ${cfg.balde.nome}` : 'a sua lista do Microsoft To Do'
      const v = await pedir(noPlanner ? 'Criar tarefa no Planner' : 'Criar tarefa no To Do', [
        { k: 'titulo', label: 'Tarefa', req: true, def: `${tela.nome} · ${onde}` }, { k: 'prazo', label: 'Prazo', type: 'date' }, { k: 'texto', label: 'Detalhes', type: 'textarea' },
      ], { ok: 'Criar tarefa', msg: `A tarefa vai para ${destino}${noPlanner ? ', atribuída a você' : ''}.` },
      (r) => (r.titulo.length > 250 ? 'A tarefa tem no máximo 250 caracteres.' : r.prazo && !/^\d{4}-\d{2}-\d{2}$/.test(r.prazo) ? 'Informe o prazo como data.' : r.texto.length > 4000 ? 'Os detalhes têm no máximo 4000 caracteres.' : null))
      if (!v) return
      setOcupado('Criando a tarefa…')
      const r = await m.criarTarefa(cfg, { titulo: v.titulo, prazo: v.prazo, texto: v.texto, origem, contaId: c?.id })
      await anotar({ servico: 'tarefa', destino: `${r.onde} · ${v.titulo}${v.prazo ? ' · prazo ' + v.prazo.split('-').reverse().join('/') : ''}`, link: r.link })
      setFeito({ titulo: 'Tarefa criada', texto: `“${v.titulo}” foi criada em ${r.onde}${v.prazo ? `, com prazo em ${v.prazo.split('-').reverse().join('/')}` : ''}.${r.comDescricao ? '' : ' Os detalhes não foram gravados; complete na própria tarefa.'}`, link: r.link, rotulo: 'Abrir a tarefa' })
    },
    async email(m) {
      const p = planilha(); const cabe = p && p.bytes.length <= m.LIMITE_ANEXO; const porLink = p && !cabe && servicoPronto(cfg, 'onedrive')
      if (p && !cabe && !porLink) return avisar(`A planilha desta tela tem ${tamanho(p.bytes.length)}, acima do limite de anexo (${tamanho(m.LIMITE_ANEXO)}). Filtre a tela para reduzir, ou peça para ligar o OneDrive em Microsoft 365 → Configuração, que o e-mail segue com o link.`, 'alerta')
      const v = await pedir('Enviar por e-mail (Outlook)', [
        { k: 'para', label: 'Para', req: true, dica: 'Um ou mais e-mails, separados por vírgula.' }, { k: 'cc', label: 'Com cópia' },
        { k: 'assunto', label: 'Assunto', req: true, def: `${tela.nome} · ${onde}` },
        { k: 'texto', label: 'Mensagem', type: 'textarea', req: true, def: p ? `Segue a planilha “${tela.nome}” (${onde}), gerada pela EAR em ${quando(new Date())}.` : '' },
      ], { ok: 'Enviar', msg: !p ? 'Esta tela não tem tabela com dados: o e-mail segue sem anexo.' : cabe ? `Anexo: ${p.nome} (${tamanho(p.bytes.length)}). O e-mail sai da sua caixa e fica nos seus itens enviados.`
        : `A planilha tem ${tamanho(p.bytes.length)}: ela é salva na Microsoft 365 e o e-mail segue com o link, sem anexo.` },
      (r) => conferirEmails(r.para, 'Para', true) || conferirEmails(r.cc, 'Com cópia', false) || (r.assunto.length > 200 ? 'O assunto tem no máximo 200 caracteres.' : null))
      if (!v) return
      setOcupado('Enviando o e-mail…')
      let texto = v.texto; let link = ''
      if (porLink) { const s = await m.salvarArquivo(cfg, { ...p, pasta }); link = s.link; texto += `\n\nPlanilha: ${s.link}` }
      const para = listaDeEmails(v.para); const cc = listaDeEmails(v.cc).filter((e) => !para.includes(e))
      await m.enviarEmail(cfg, { para, cc, assunto: v.assunto, texto, anexo: cabe ? p : null, origem })
      await anotar({ servico: 'email', destino: [...para, ...cc].join(', '), arquivo: p?.nome, link })
      setFeito({ titulo: 'E-mail enviado', texto: `Enviado pela sua caixa para ${para.join(', ')}${cc.length ? `, com cópia para ${cc.join(', ')}` : ''}.${cabe ? ` Anexo: ${p.nome}.` : ''}` })
    },
    async calendario(m) {
      const v = await pedir('Agendar no calendário (Outlook)', [
        { k: 'titulo', label: 'Título', req: true, def: `${tela.nome} · ${onde}` },
        { k: 'inicio', label: 'Início', type: 'datetime-local', req: true, def: proximaHora() }, { k: 'minutos', label: 'Duração (minutos)', type: 'number', req: true, def: '60' },
        { k: 'convidados', label: 'Convidados', dica: 'E-mails separados por vírgula. Em branco, o compromisso fica só no seu calendário.' },
        { k: 'online', label: 'Reunião do Teams', options: [{ v: 'sim', l: 'Sim, criar o link da reunião' }, { v: 'nao', l: 'Não' }], def: 'nao' },
        { k: 'local', label: 'Local' }, { k: 'texto', label: 'Descrição', type: 'textarea' },
      ], { ok: 'Agendar', msg: 'O compromisso entra no seu calendário do Outlook e os convidados recebem o convite por e-mail.' },
      (r) => { const i = new Date(r.inicio); const n = Number(r.minutos)
        return Number.isNaN(i.getTime()) ? 'Informe a data e a hora do início.' : !(n >= 5 && n <= 1440) ? 'A duração vai de 5 minutos a 24 horas (1440 minutos).' : r.titulo.length > 200 ? 'O título tem no máximo 200 caracteres.' : conferirEmails(r.convidados, 'Convidados', false) })
      if (!v) return
      setOcupado('Agendando…')
      const inicio = new Date(v.inicio); const fim = new Date(inicio.getTime() + Number(v.minutos) * 60000); const convidados = listaDeEmails(v.convidados)
      const r = await m.criarEvento(cfg, { titulo: v.titulo, inicio, fim, convidados, texto: v.texto, online: v.online === 'sim', local: v.local, origem })
      await anotar({ servico: 'calendario', destino: `${v.titulo} · ${quando(inicio)}${convidados.length ? ' · ' + convidados.join(', ') : ''}`, link: r.reuniao || r.link })
      setFeito({ titulo: 'Compromisso agendado', texto: `“${v.titulo}” em ${quando(inicio)}, por ${v.minutos} minutos.${convidados.length ? ` Convite enviado a ${convidados.join(', ')}.` : ''}`,
        link: r.link, rotulo: 'Abrir no calendário', link2: r.reuniao, rotulo2: 'Link da reunião do Teams' })
    },
    async teams(m) {
      const p = planilha(); const canal = `${cfg.equipe.nome} › ${cfg.canal.nome}`
      const v = await pedir('Publicar no Teams', [{ k: 'texto', label: 'Mensagem', type: 'textarea', req: true, def: p ? `Planilha “${tela.nome}” (${onde}) atualizada.` : '' }],
        { ok: 'Publicar', msg: `Canal: ${canal}. ${p ? `A planilha da tela (${tamanho(p.bytes.length)}) vai junto, nos arquivos do canal.` : 'Esta tela não tem tabela com dados: vai só a mensagem.'} A mensagem sai no seu nome.` },
        (r) => (r.texto.length > 4000 ? 'A mensagem tem no máximo 4000 caracteres.' : null))
      if (!v) return
      setOcupado('Publicando no Teams…')
      const s = p ? await m.salvarArquivo(cfg, { ...p, pasta, noCanal: true }) : null
      const r = await m.publicarNoTeams(cfg, { texto: v.texto, link: s?.link, nomeLink: s?.nome, origem })
      await anotar({ servico: 'teams', destino: canal, arquivo: s?.nome, link: s?.link || r.link })
      setFeito({ titulo: 'Publicado no Teams', texto: `Mensagem publicada em ${canal}.${s ? ` Planilha: ${s.nome}.` : ''}`, link: r.link, rotulo: 'Abrir no Teams', link2: s?.link, rotulo2: 'Abrir a planilha' })
    },
  }
  // tudo começa no clique: conecta a conta se for preciso (a janela da Microsoft só abre logo após um clique) e faz a ação
  const agir = async (k) => {
    if (ocupado) return
    setAberto(false)
    try { setOcupado(conta ? 'Aguarde…' : 'Conectando…'); const { m, conta: c } = await usar(cfg, eu); setOcupado(null); await (k ? ACOES[k](m, c) : avisar('Conta Microsoft conectada.', 'ok')) }
    catch (e) { avisar(/Failed to fetch|NetworkError|Load failed/i.test(e.message) ? 'Sem conexão. Verifique a internet e tente de novo.' : e.message) }
    finally { setOcupado(null) }
  }
  const itens = [
    servicoPronto(cfg, 'onedrive') && { k: 'onedrive', nome: cfg.destino === 'canal' ? 'Salvar no SharePoint da equipe' : 'Salvar no OneDrive', faz: 'A planilha desta tela, pronta para abrir no Excel' },
    servicoPronto(cfg, 'onedrive') && { k: 'excel', nome: 'Atualizar a planilha fixa', faz: 'Substitui a planilha desta tela no mesmo endereço, sem criar arquivo novo' },
    servicoPronto(cfg, 'email') && { k: 'email', nome: 'Enviar por e-mail', faz: 'Pelo seu Outlook, com a planilha desta tela' },
    servicoPronto(cfg, 'calendario') && { k: 'calendario', nome: 'Agendar no calendário', faz: 'Compromisso no Outlook ou reunião do Teams' },
    servicoPronto(cfg, 'teams') && { k: 'teams', nome: 'Publicar no Teams', faz: `Aviso em ${cfg.equipe?.nome} › ${cfg.canal?.nome}` },
    servicoPronto(cfg, 'tarefas') && { k: 'tarefas', nome: 'Criar tarefa', faz: cfg.tarefas === 'planner' ? `No Planner, em ${cfg.plano?.nome} › ${cfg.balde?.nome}` : 'Na sua lista do Microsoft To Do' },
  ].filter(Boolean)

  return (
    <div className="sino ms-menu" ref={raiz} data-grava>
      <button className="sec excel" onClick={() => { setAberto(!aberto); sdk().catch(() => null) }} aria-haspopup="menu" aria-expanded={aberto} disabled={!!ocupado}
        title="Leva o que está na tela para a Microsoft 365: OneDrive e Excel, Outlook, calendário, Teams e tarefas"><IconeMicrosoft /><span>{ocupado || 'Microsoft'}</span></button>
      {aberto && <div className="sino-lista" role="menu" aria-label="Microsoft 365">
        <div className="sino-topo"><b>Microsoft 365</b><a className="link" href="#microsoft" onClick={() => setAberto(false)}>Configurar</a></div>
        {itens.map((i) => <button key={i.k} role="menuitem" className="sino-item" onClick={() => agir(i.k)}><b>{i.nome}</b><span>{i.faz}</span></button>)}
        {!itens.length && <p className="nota" style={{ padding: 14 }}>Nenhum serviço da Microsoft está ligado. Quem tem acesso total liga em Microsoft 365 → Configuração.</p>}
        <div className="ms-conta">{conta === undefined ? <small>Conferindo a conexão…</small>
          : conta ? <small>Conectado como <b>{conta.conta || conta.nome}</b></small>
            : <><small>Conta Microsoft não conectada neste navegador.</small><button className="link" onClick={() => agir(null)}>Conectar</button></>}</div>
      </div>}
      {/* a janela de resultado abre fora do cabeçalho (que é fixo e tem camada própria), no centro da tela como as demais */}
      {feito && createPortal(<Modal titulo={feito.titulo} onClose={() => setFeito(null)}>
        <p className="dialogo-msg">{feito.texto}</p>
        <div className="form-acoes">
          {seguro(feito.link2) && <a className="botao sec" href={seguro(feito.link2)} target="_blank" rel="noopener noreferrer">{feito.rotulo2}</a>}
          {seguro(feito.link) && <a className="botao sec" href={seguro(feito.link)} target="_blank" rel="noopener noreferrer">{feito.rotulo}</a>}
          <button onClick={() => setFeito(null)}>Fechar</button></div>
      </Modal>, document.body)}
    </div>
  )
}
