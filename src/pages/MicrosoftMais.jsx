// Microsoft 365 — o que entra na EAR e o que roda no servidor (complemento de ./Microsoft.jsx).
//   Receber: anexos de e-mail do Outlook e arquivos do OneDrive trazidos para os anexos da obra, com registro.
//   Tarefas: onde as tarefas criadas pelo botão Microsoft vão parar (To Do da pessoa ou plano do Planner).
//   Servidor e avisos: envio automático pela caixa da empresa e aviso de e-mail novo, sem ninguém conectado.
// Ver docs/microsoft-365.md.
import { useEffect, useState } from 'react'
import { useApp } from '../App'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Selo, Carregando, avisar, confirmar, perguntar, tentar, dataHora } from '../lib/util'
import { usar, guardarRecebido, LIMITE_RECEBER } from '../lib/ms'

const erroDeRede = (e) => (/Failed to fetch|NetworkError|Load failed/i.test(e.message) ? 'Sem conexão. Verifique a internet e tente de novo.' : e.message)
const tamanho = (n) => (n >= 1048576 ? (n / 1048576).toFixed(1).replace('.', ',') + ' MB' : Math.max(1, Math.round((n || 0) / 1024)) + ' KB')
const PERFIS_QUE_ANEXAM = ['diretor', 'engenheiro', 'controller', 'adm', 'adm_equip']

// ---------- Tarefas: destino (dentro da Configuração)
export function ConfigTarefas({ f, setF, cfg, eu }) {
  const [planos, setPlanos] = useState(null); const [baldes, setBaldes] = useState(null); const [buscando, setBuscando] = useState(null)
  // planos e grupos vêm da conta Microsoft de quem está configurando (a pessoa precisa participar do plano)
  const comTarefas = () => ({ ...cfg, servicos: { ...cfg.servicos, tarefas: true } })
  const buscarPlanos = async () => { setBuscando('planos'); try { const c = comTarefas(); const { m } = await usar(c, eu); setPlanos(await m.planos(c)) } catch (e) { avisar(erroDeRede(e)) } finally { setBuscando(null) } }
  const escolherPlano = async (id) => {
    const p = (planos || []).find((x) => x.id === id) || null; setF((x) => ({ ...x, plano: p && { id: p.id, nome: p.nome }, balde: null, tarefas: 'todo' })); setBaldes(null); if (!p) return
    setBuscando('baldes'); try { const c = comTarefas(); const { m } = await usar(c, eu); setBaldes(await m.baldes(c, id)) } catch (e) { avisar(erroDeRede(e)) } finally { setBuscando(null) } }
  const escolherBalde = (id) => { const b = (baldes || []).find((x) => x.id === id) || null; setF((x) => ({ ...x, balde: b && { id: b.id, nome: b.nome }, tarefas: b ? 'planner' : 'todo' })) }
  return (
    <div className="ms-teams">
      <b>Tarefas</b>
      {!cfg ? <p className="nota">Grave os dois identificadores e conecte a sua conta; depois volte aqui se quiser mandar as tarefas para um plano do Planner.</p> : <>
        <p className="nota">Destino atual: {f.tarefas === 'planner' && f.plano && f.balde ? <b>Planner › {f.plano.nome} › {f.balde.nome}</b> : <b>a lista de cada pessoa no Microsoft To Do</b>}.
          Para a equipe acompanhar num quadro só, escolha um plano do Planner e o grupo de tarefas onde elas entram.</p>
        <div className="linha">
          <button type="button" data-grava className="sec" onClick={buscarPlanos} disabled={!!buscando}>{buscando === 'planos' ? 'Buscando…' : planos ? 'Atualizar a lista de planos' : 'Buscar meus planos do Planner'}</button>
          {planos && <select data-edita value={f.plano?.id || ''} onChange={(e) => escolherPlano(e.target.value)} aria-label="Plano do Planner"><option value="">Escolha o plano…</option>
            {f.plano && !planos.some((p) => p.id === f.plano.id) && <option value={f.plano.id}>{f.plano.nome}</option>}{planos.map((p) => <option key={p.id} value={p.id}>{p.nome}</option>)}</select>}
          {buscando === 'baldes' && <span className="nota">Buscando os grupos de tarefas…</span>}
          {baldes && <select data-edita value={f.balde?.id || ''} onChange={(e) => escolherBalde(e.target.value)} aria-label="Grupo de tarefas do plano"><option value="">Escolha o grupo de tarefas…</option>
            {baldes.map((b) => <option key={b.id} value={b.id}>{b.nome}</option>)}</select>}
          {f.plano && <button type="button" data-grava className="link" onClick={() => setF((x) => ({ ...x, plano: null, balde: null, tarefas: 'todo' }))}>Voltar para o To Do de cada pessoa</button>}
        </div>
        {planos && !planos.length && <p className="nota">A sua conta Microsoft não participa de nenhum plano do Planner.</p>}
        {baldes && !baldes.length && <p className="nota">Este plano ainda não tem grupo de tarefas. Crie um no Planner e busque de novo.</p>}
      </>}
    </div>
  )
}

// ---------- Receber: da Microsoft para os anexos da obra
export function Receber({ cfg, eu }) {
  const { obras, obra, eh, consulta } = useApp()
  const pode = !consulta && eh(...PERFIS_QUE_ANEXAM)
  const [obraId, setObraId] = useState(obra && !obra.vazia ? obra.id : '')
  const [fonte, setFonte] = useState('email'); const [ocupado, setOcupado] = useState(null)
  const [busca, setBusca] = useState(''); const [emails, setEmails] = useState(null); const [aberto, setAberto] = useState(null)   // aberto: { id, anexos }
  const [trilha, setTrilha] = useState([]); const [pasta, setPasta] = useState(null)   // pasta: { onde, itens }
  const recebidos = useDados(() => q(sb.from('microsoft_recebidos').select('*, obras(codigo)').order('em', { ascending: false }).limit(200)), [])
  const rodar = (rotulo, f) => async () => { if (ocupado) return; setOcupado(rotulo); try { await f() } catch (e) { avisar(erroDeRede(e)) } finally { setOcupado(null) } }

  const buscarEmails = rodar('Buscando…', async () => { const { m } = await usar(cfg, eu); setAberto(null); setEmails(await m.emailsComAnexo(cfg, busca)) })
  const abrirEmail = (e) => rodar('Abrindo…', async () => { if (aberto?.id === e.id) return setAberto(null); const { m } = await usar(cfg, eu); setAberto({ id: e.id, anexos: await m.anexosDoEmail(cfg, e.id) }) })()
  const abrirPasta = (p, novaTrilha) => rodar('Abrindo…', async () => { const { m } = await usar(cfg, eu); setPasta(await m.listarPasta(cfg, p)); setTrilha(novaTrilha) })()

  // Traz um arquivo: confere a obra e o tamanho, pede a descrição, baixa da Microsoft e guarda nos anexos da obra
  const trazer = async (a, de) => {
    if (ocupado) return
    const alvo = obras.find((o) => o.id === obraId); if (!alvo) return avisar('Escolha a obra que vai receber o arquivo.', 'alerta')
    if (a.bytes > LIMITE_RECEBER) return avisar(`Este arquivo tem ${tamanho(a.bytes)}, acima do limite de ${tamanho(LIMITE_RECEBER)} para trazer pela EAR.`, 'alerta')
    const r = await perguntar('Trazer para a EAR', [{ k: 'd', label: 'O que é este arquivo', def: de.assunto || '' }], { ok: 'Trazer', msg: `${a.nome} (${tamanho(a.bytes)}) entra nos anexos da obra ${alvo.codigo} · ${alvo.nome} e fica no registro, no seu nome.` })
    if (!r) return
    setOcupado('Trazendo…')
    try {
      const { m } = await usar(cfg, eu)
      const bytes = de.email ? await m.baixarAnexo(cfg, de.email, a.id) : await m.baixarArquivo(cfg, a)
      if (bytes.length > LIMITE_RECEBER) throw new Error(`O arquivo tem ${tamanho(bytes.length)}, acima do limite de ${tamanho(LIMITE_RECEBER)}.`)
      await guardarRecebido({ obraId: alvo.id, origem: de.email ? 'email' : 'onedrive', remetente: de.remetente, assunto: de.assunto, nome: a.nome, tipo: a.tipo, bytes, descricao: r.d, recebidoEm: de.em })
      avisar(`${a.nome} guardado nos anexos da obra ${alvo.codigo}.`, 'ok'); recebidos.recarregar()
    } catch (e) { avisar(erroDeRede(e)) } finally { setOcupado(null) }
  }
  const abrirGuardado = (x) => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(x.path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })

  return (<>
    {pode && <section className="bloco"><div className="bloco-topo"><h3>Trazer da Microsoft</h3>{ocupado && <Selo>{ocupado}</Selo>}</div>
      <p className="nota">Você escolhe o arquivo; a EAR guarda uma cópia nos anexos da obra e registra quem trouxe, quando e de onde veio. Nada é lido nem trazido sozinho, e nada é alterado na Microsoft.</p>
      <div className="linha">
        <label className="linha"><span>Obra que recebe</span><select value={obraId} onChange={(e) => setObraId(e.target.value)} aria-label="Obra que recebe o arquivo"><option value="">Escolha a obra…</option>
          {obras.map((o) => <option key={o.id} value={o.id}>{o.codigo} · {o.nome}</option>)}</select></label>
        <div className="abas" style={{ margin: 0 }}>{[['email', 'E-mail (Outlook)'], ['onedrive', cfg.destino === 'canal' ? 'Arquivos do canal' : 'OneDrive']].map(([k, l]) => <button key={k} type="button" className={fonte === k ? 'ativo' : ''} onClick={() => setFonte(k)}>{l}</button>)}</div>
      </div>

      {fonte === 'email' && <>
        <form className="linha" onSubmit={(e) => { e.preventDefault(); buscarEmails() }}>
          <input value={busca} onChange={(e) => setBusca(e.target.value)} placeholder="Remetente, assunto ou palavra (em branco: os mais recentes)" maxLength={80} aria-label="Buscar e-mails" style={{ flex: '1 1 260px' }} />
          <button data-grava disabled={!!ocupado}>{emails ? 'Buscar de novo' : 'Buscar e-mails com anexo'}</button></form>
        {emails && <table><thead><tr><th style={{ width: 150 }}>Recebido</th><th style={{ width: '30%' }}>De</th><th>Assunto</th><th /></tr></thead>
          <tbody>{emails.map((e) => [<tr key={e.id}><td>{dataHora(e.em)}</td><td>{e.de || '—'}</td><td>{e.assunto}</td>
            <td className="acoes"><button className="link" onClick={() => abrirEmail(e)}>{aberto?.id === e.id ? 'Fechar' : 'Ver anexos'}</button></td></tr>,
          aberto?.id === e.id && <tr key={e.id + 'a'}><td colSpan={4}>{aberto.anexos.length ? <div className="ms-anexos">{aberto.anexos.map((a) => <span key={a.id}><b>{a.nome}</b> <small>{tamanho(a.bytes)}</small>
            <button data-grava className="link" onClick={() => trazer(a, { email: e.id, remetente: e.de, assunto: e.assunto, em: e.em })}>Trazer para a EAR</button></span>)}</div>
            : <span className="nota">Este e-mail só tem imagens no corpo da mensagem, sem arquivo anexado.</span>}</td></tr>])}
          {!emails.length && <tr><td colSpan={4} className="vazio">Nenhum e-mail com anexo encontrado na sua caixa de entrada.</td></tr>}</tbody></table>}
        <p className="nota">A busca olha a sua caixa de entrada do Outlook, pela sua conta. Mostra até 40 e-mails com anexo.</p>
      </>}

      {fonte === 'onedrive' && <>
        <div className="linha">
          {!pasta ? <button data-grava onClick={() => abrirPasta(null, [])} disabled={!!ocupado}>Abrir {cfg.destino === 'canal' ? 'os arquivos do canal' : 'o meu OneDrive'}</button>
            : <span className="ms-trilha"><button className="link" onClick={() => abrirPasta(null, [])}>{pasta.onde}</button>
              {trilha.map((p, i) => <span key={p.id}> › <button className="link" onClick={() => abrirPasta(p, trilha.slice(0, i + 1))}>{p.nome}</button></span>)}</span>}
        </div>
        {pasta && <table><thead><tr><th>Nome</th><th style={{ width: 110 }}>Tamanho</th><th style={{ width: 150 }}>Alterado</th><th /></tr></thead>
          <tbody>{pasta.itens.map((i) => <tr key={i.id}><td>{i.pasta ? <button className="link" onClick={() => abrirPasta(i, [...trilha, { id: i.id, drive: i.drive, nome: i.nome }])}>{i.nome}/</button> : i.nome}</td>
            <td>{i.pasta ? '—' : tamanho(i.bytes)}</td><td>{dataHora(i.em)}</td>
            <td className="acoes">{!i.pasta && <button data-grava className="link" onClick={() => trazer(i, { remetente: [pasta.onde, ...trilha.map((p) => p.nome)].join(' › '), assunto: '', em: i.em })}>Trazer para a EAR</button>}</td></tr>)}
          {!pasta.itens.length && <tr><td colSpan={4} className="vazio">Pasta vazia.</td></tr>}</tbody></table>}
        <p className="nota">Mostra até 200 itens por pasta. Para usar uma planilha trazida numa importação (colaboradores, cartão combustível, extrato), abra o arquivo guardado e use o botão de importar da tela.</p>
      </>}
    </section>}
    {!pode && <p className="nota">{consulta ? 'O seu acesso é somente de consulta: você vê o que foi trazido, mas não traz arquivos.' : 'O seu setor não anexa arquivos nas obras; você vê o que foi trazido nas obras que acompanha.'}</p>}

    <section className="bloco"><div className="bloco-topo"><h3>Trazidos da Microsoft</h3><Selo>{recebidos.dados?.length ?? '…'}</Selo></div>
      <Erro msg={recebidos.erro} />
      {!recebidos.dados ? !recebidos.erro && <Carregando /> : <table><thead><tr><th style={{ width: 150 }}>Quando</th><th>Quem</th><th>Obra</th><th>Origem</th><th>De onde veio</th><th>Arquivo</th><th /></tr></thead>
        <tbody>{recebidos.dados.map((x) => <tr key={x.id}><td>{dataHora(x.em)}</td><td>{x.quem}</td><td>{x.obras?.codigo || '—'}</td><td>{x.origem === 'email' ? 'E-mail' : 'OneDrive'}</td>
          <td>{[x.remetente, x.assunto].filter(Boolean).join(' · ') || '—'}</td><td>{x.descricao ? <>{x.descricao}<br /><small className="nota">{x.arquivo}{x.bytes ? ' · ' + tamanho(x.bytes) : ''}</small></> : x.arquivo}</td>
          <td className="acoes"><button className="link" onClick={() => abrirGuardado(x)}>Abrir</button></td></tr>)}
        {!recebidos.dados.length && <tr><td colSpan={7} className="vazio">Nada foi trazido da Microsoft ainda.</td></tr>}</tbody></table>}
      <p className="nota">Registro do que entrou na plataforma pela Microsoft: não se altera nem se apaga. Mostra os 200 mais recentes das obras que você acompanha.</p>
    </section>
  </>)
}

// ---------- Servidor e avisos (só quem tem acesso total)
const PERMISSOES_DE_APLICATIVO = [['Mail.Send', 'Enviar o resumo diário e o link do checklist pela caixa da empresa'], ['Mail.Read', 'Ler remetente e assunto do e-mail novo, para o aviso']]
async function servidor(acao) {
  const { data, error } = await sb.functions.invoke('microsoft-avisos', { body: { acao } })
  if (error) { const j = await Promise.resolve(error.context?.json?.()).catch(() => null)
    throw new Error(j?.erro || (error.context?.status === 404 ? 'A função do servidor (microsoft-avisos) ainda não foi publicada. A Drap publica; veja o passo a passo abaixo.' : 'A função do servidor não respondeu. Verifique a internet e tente de novo.')) }
  if (data?.erro) throw new Error(data.erro)
  return data
}
export function Servidor({ cfg, edita }) {
  const [s, setS] = useState(null); const [erro, setErro] = useState(null); const [ocupado, setOcupado] = useState(null)
  const avisos = useDados(() => q(sb.from('microsoft_avisos').select('*').order('em', { ascending: false }).limit(100)), [])
  useEffect(() => { servidor('situacao').then(setS, (e) => setErro(erroDeRede(e))) }, [])
  const rodar = (rotulo, acao, antes) => async () => {
    if (ocupado || (antes && !(await antes()))) return
    setOcupado(rotulo)
    try { const r = await servidor(acao); if (r.assinaturas) setS(r); avisar(r.ok || 'Feito.', 'ok'); avisos.recarregar() } catch (e) { avisar(erroDeRede(e)) } finally { setOcupado(null) }
  }
  const ativa = (s?.assinaturas || []).find((a) => a.ativa)
  const passo = (ok, texto) => <li>{ok ? '✔' : '○'} {texto}</li>
  return (<>
    <section className="bloco"><div className="bloco-topo"><h3>Parte do servidor</h3>{erro ? <Selo tom="ruim">sem resposta</Selo> : !s ? <Selo>conferindo…</Selo> : s.pronto ? <Selo tom="ok">pronta</Selo> : <Selo tom="alerta">incompleta</Selo>}</div>
      <p>É o que a EAR faz na Microsoft <b>sem ninguém conectado</b>: o resumo diário e o link do checklist saem pela caixa da empresa, e cada e-mail novo nessa caixa vira um aviso no sino de quem tem acesso total.</p>
      <p className="nota">Aqui o aplicativo se identifica com um <b>segredo</b> e usa permissões de aplicativo, que valem para a caixa inteira. Por isso o segredo fica só no cofre das funções do servidor: não é digitado nesta tela, não vai para o banco e não vai por conversa nem por e-mail.</p>
      <Erro msg={erro} />
      {s && <ul className="ms-passos" style={{ listStyle: 'none', paddingLeft: 0 }}>
        {passo(!!cfg, 'Aplicativo da empresa configurado (aba Configuração)')}
        {passo(!!s.caixa, s.caixa ? `Caixa da empresa: ${s.caixa}` : 'Caixa da empresa informada na aba Configuração')}
        {passo(s.segredo, 'Segredo do aplicativo gravado no servidor (MS_CLIENT_SECRET)')}
        {passo(s.chave, 'Chave dos avisos gravada no servidor (MS_CHAVE)')}
        {passo(!!ativa, ativa ? `Avisos ligados até ${dataHora(ativa.expira_em)} (renovação automática todo dia)` : 'Avisos de e-mail novo ligados')}
      </ul>}
      {edita && s && <div className="linha">
        <button data-grava onClick={rodar('Testando…', 'testar')} disabled={!!ocupado || !s.segredo || !s.caixa}>{ocupado === 'Testando…' ? ocupado : 'Testar o servidor'}</button>
        <button data-grava className="sec" onClick={rodar('Enviando…', 'teste_envio')} disabled={!!ocupado || !s.segredo || !s.caixa}>{ocupado === 'Enviando…' ? ocupado : 'Enviar e-mail de teste para mim'}</button>
        {!ativa && <button data-grava className="sec" onClick={rodar('Ligando…', 'ligar')} disabled={!!ocupado || !s.pronto}>{ocupado === 'Ligando…' ? ocupado : 'Ligar os avisos de e-mail novo'}</button>}
        {ativa && <button data-grava className="sec" onClick={rodar('Renovando…', 'renovar')} disabled={!!ocupado}>{ocupado === 'Renovando…' ? ocupado : 'Renovar agora'}</button>}
        {ativa && <button data-grava className="sec" onClick={rodar('Desligando…', 'desligar', () => confirmar('A EAR para de receber aviso de e-mail novo na caixa da empresa. Os avisos já recebidos continuam no registro.', { titulo: 'Desligar os avisos', ok: 'Desligar' }))} disabled={!!ocupado}>Desligar os avisos</button>}
      </div>}
      {ativa?.ultimo_erro && <p className="nota">Última falha na renovação: {ativa.ultimo_erro}</p>}
      <p className="nota">“Testar o servidor” só consulta a caixa. “Enviar e-mail de teste” manda uma mensagem para o seu e-mail da EAR e fica no registro de envios.</p>
    </section>

    <section className="bloco"><div className="bloco-topo"><h3>Como ligar a parte do servidor</h3></div>
      <ol className="ms-passos">
        <li>Na aba <b>Configuração</b>, informe a <b>caixa da empresa</b> (o endereço que envia e recebe pela EAR; o ideal é uma caixa compartilhada, criada para isso) e grave.</li>
        <li>No mesmo aplicativo, em <b>entra.microsoft.com → Permissões de API → Adicionar uma permissão → Microsoft Graph → Permissões de aplicativo</b>, o administrador marca:
          <span className="ms-escopos">{PERMISSOES_DE_APLICATIVO.map(([p, para]) => <code key={p} title={para}>{p}</code>)}</span> e clica em <b>Conceder consentimento do administrador</b>.</li>
        <li><b>Restringir o aplicativo à caixa da empresa.</b> Sem isso, a permissão de aplicativo vale para todas as caixas da empresa. O administrador do Exchange limita o aplicativo a uma única caixa (controle de acesso por função para aplicativos, ou política de acesso de aplicativo). Não pule este passo.</li>
        <li>Em <b>Certificados e segredos → Novo segredo do cliente</b>, criar o segredo e copiar o campo <b>Valor</b>. Anotar o vencimento: vencido, o servidor para até o segredo ser trocado.</li>
        <li>A Drap grava o Valor em <code>MS_CLIENT_SECRET</code> e uma chave longa e aleatória em <code>MS_CHAVE</code>, nos segredos das funções do servidor, guarda a mesma chave no cofre do banco e publica a função <code>microsoft-avisos</code>.</li>
        <li>Volte aqui: <b>Testar o servidor</b>, depois <b>Ligar os avisos de e-mail novo</b>.</li>
      </ol>
      {s?.endereco && <p className="nota">Endereço que a Microsoft chama a cada aviso: <code>{s.endereco}</code></p>}
    </section>

    <section className="bloco"><div className="bloco-topo"><h3>Avisos recebidos da Microsoft</h3><Selo>{avisos.dados?.length ?? '…'}</Selo></div>
      <Erro msg={avisos.erro} />
      {avisos.dados && <table><thead><tr><th style={{ width: 150 }}>Chegou</th><th style={{ width: '22%' }}>Caixa</th><th style={{ width: '26%' }}>De</th><th>Assunto</th><th style={{ width: 80 }}>Anexo</th></tr></thead>
        <tbody>{avisos.dados.map((a) => <tr key={a.id}><td>{dataHora(a.recebido_em || a.em)}</td><td>{a.caixa || '—'}</td><td>{a.remetente || '—'}</td><td>{a.assunto || '—'}</td><td>{a.tem_anexo ? 'sim' : a.tem_anexo === false ? 'não' : '—'}</td></tr>)}
          {!avisos.dados.length && <tr><td colSpan={5} className="vazio">Nenhum aviso recebido ainda.</td></tr>}</tbody></table>}
      <p className="nota">A EAR guarda só remetente, assunto e data de cada e-mail novo, não o conteúdo. Para guardar um anexo na obra, use a aba Receber. Mostra os 100 mais recentes.</p>
    </section>
  </>)
}
