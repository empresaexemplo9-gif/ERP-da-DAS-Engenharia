import { useEffect, useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Selo, dataHora, num, tentar, Carregando, avisar, confirmar } from '../lib/util'
import { temPasta, pastaVinculada, vincular, desvincular, permitida, copiarParaPasta, baixarZip, conferirPasta, autoLigado, definirAuto } from '../lib/backupLocal'

const TAM = (b) => { const n = Number(b) || 0; return n >= 1048576 ? `${num(n / 1048576, 1)} MB` : `${num(n / 1024, 0)} kB` }
const SIT = { ok: ['Concluído', 'ok'], erro: ['Falhou', 'ruim'], rodando: ['Em andamento', 'azul'] }

// Cópia de segurança fora do Supabase: dados de todas as tabelas e arquivos anexados, todo dia às 03h20, num armazenamento privado.
export default function Backup() {
  const { dados, erro, recarregar } = useDados(() => q(sb.rpc('backup_situacao')), [])
  if (erro) return <section className="bloco"><h3>Cópia de segurança</h3><Erro msg={erro} /></section>
  if (!dados) return <section className="bloco"><h3>Cópia de segurança</h3><Carregando /></section>
  const horas = dados.ultimo_ok ? (Date.now() - new Date(dados.ultimo_ok).getTime()) / 3600000 : null
  const andando = dados.ultimas.some((x) => x.status === 'rodando')
  const pedir = () => tentar(() => q(sb.rpc('backup_agora')), () => setTimeout(recarregar, 4000), 'Backup iniciado. Leva de um a alguns minutos; atualize para acompanhar.')
  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Cópia de segurança</h3>
        <button className="sec" onClick={recarregar}>Atualizar</button>
        <button data-grava onClick={pedir} disabled={andando || !dados.configurado}>Fazer backup agora</button></div>
      <p className="nota">Todo dia às 03h20 o sistema copia os dados de todas as tabelas, os usuários e os arquivos anexados (fotos, notas, documentos) para um armazenamento privado fora do banco de dados. Ficam guardadas as cópias dos últimos 30 dias e a do dia 1º de cada mês por pouco mais de um ano; os arquivos anexados são copiados uma vez e atualizados quando mudam.</p>
      {!dados.configurado && <p className="aviso">O backup externo ainda não está configurado neste ambiente (faltam as chaves no cofre do banco).</p>}
      {dados.configurado && (horas == null ? <p className="aviso">Ainda não há nenhum backup concluído.</p>
        : horas > 36 ? <p className="aviso">Atenção: o último backup concluído foi em {dataHora(dados.ultimo_ok)}, há mais de 36 horas. Peça um backup agora e, se falhar, avise o suporte.</p>
          : <p className="nota"><Selo tom="ok">em dia</Selo> Último backup concluído em {dataHora(dados.ultimo_ok)}.</p>)}
      <p className="nota">Arquivos anexados copiados: {num(dados.arquivos_copiados, 0)} ({TAM(dados.arquivos_bytes)}) · aguardando cópia: {num(dados.arquivos_pendentes, 0)}{Number(dados.arquivos_com_falha) > 0 && <> · <Selo tom="ruim">{dados.arquivos_com_falha} com falha</Selo></>}</p>
      <NoComputador ultimo={dados.ultimo_local} aoTerminar={recarregar} />
      <h4>Histórico</h4>
      <div className="rolagem"><table>
        <thead><tr><th>Início</th><th>Tipo</th><th>Situação</th><th className="dir">Tabelas</th><th className="dir">Linhas</th><th className="dir">Arquivos novos</th><th className="dir">Tamanho</th><th>Observação</th></tr></thead>
        <tbody>{dados.ultimas.map((x) => <tr key={x.id}><td>{dataHora(x.inicio)}</td><td>{x.tipo === 'local' ? `No computador${x.pedido_por ? ' · ' + x.pedido_por : ''}` : x.tipo === 'manual' ? `Manual${x.pedido_por ? ' · ' + x.pedido_por : ''}` : 'Automático'}</td>
          <td><Selo tom={SIT[x.status][1]}>{SIT[x.status][0]}</Selo></td><td className="dir">{num(x.tabelas, 0)}</td><td className="dir">{num(x.linhas, 0)}</td><td className="dir">{num(x.arquivos, 0)}</td><td className="dir">{TAM(x.bytes)}</td><td>{x.erro || (x.tipo === 'local' ? x.pasta : '—')}</td></tr>)}
          {!dados.ultimas.length && <tr><td colSpan="8" className="vazio">Nenhum backup registrado ainda.</td></tr>}</tbody>
      </table></div>
    </section>
  )
}

// Backup no computador do diretor: a pasta escolhida fica vinculada a este navegador
function NoComputador({ ultimo, aoTerminar }) {
  const [pasta, setPasta] = useState(null); const [andamento, setAndamento] = useState(null); const [auto, setAuto] = useState(autoLigado())
  useEffect(() => { pastaVinculada().then((h) => setPasta(h || null)) }, [])
  const rodar = async (fn, ok) => { if (andamento) return; setAndamento('Preparando…')
    try { const r = await fn(setAndamento); avisar(ok(r), r.erros?.length ? 'alerta' : 'ok'); aoTerminar() } catch (e) { if (e?.name !== 'AbortError') avisar('Não terminou: ' + (e?.message || e)) } finally { setAndamento(null) } }
  const escolher = () => rodar(async () => { const h = await vincular(); setPasta(h); return h }, (h) => `Pasta “${h.name}” vinculada a este navegador. Agora é só clicar em “Copiar agora”.`)
  const copiar = () => rodar(async (p) => { if (!(await permitida(pasta, true))) throw new Error('O navegador não liberou a gravação na pasta. Clique de novo e escolha “Permitir”.'); return copiarParaPasta(pasta, p) },
    (r) => `Cópia concluída: ${num(r.linhas, 0)} linha(s) de ${r.tabelas} tabelas e ${r.novos} anexo(s) novo(s)${r.falhas ? `; ${r.falhas} anexo(s) falharam e serão tentados na próxima` : ''}.`)
  const conferir = () => rodar(async () => { if (!(await permitida(pasta, true))) throw new Error('O navegador não liberou a leitura da pasta.'); return conferirPasta(pasta) },
    (r) => (r.erros.length ? `Cópia de ${r.dia} com problema: ${r.erros.slice(0, 3).join('; ')}${r.erros.length > 3 ? '…' : ''}. Refaça o backup.` : `Cópia de ${r.dia} íntegra: ${r.tabelas} tabelas, ${num(r.linhas, 0)} linha(s) e ${r.anexos} anexo(s) conferidos.`))
  const soltar = async () => { if (await confirmar('O sistema deixa de gravar nessa pasta. Os arquivos que já estão lá não são apagados.', { titulo: 'Desvincular a pasta', ok: 'Desvincular' })) { await desvincular(); setPasta(null) } }
  const zip = () => rodar((p) => baixarZip(p), (r) => `Arquivo EAR-backup-${r.dia}.zip gerado com ${num(r.linhas, 0)} linha(s) de ${r.tabelas} tabelas. Guarde-o em local seguro.`)
  return (
    <div className="bloco" style={{ margin: '12px 0' }}>
      <h4>Backup neste computador</h4>
      <p className="nota">Além da cópia externa, o diretor pode manter uma cópia numa pasta do próprio computador (ou de um disco externo ou pasta sincronizada). O navegador grava direto na pasta: os dados de todas as tabelas, a lista de usuários (sem senhas) e os anexos que ainda não estão lá. {ultimo ? <>Última cópia registrada: {dataHora(ultimo)}.</> : 'Ainda não há cópia registrada.'}</p>
      {temPasta() ? <>
        {pasta ? <p className="linha"><Selo tom="ok">pasta vinculada</Selo> <b>{pasta.name}/EAR-backup</b>
          <button data-grava onClick={copiar} disabled={!!andamento}>Copiar agora</button><button className="sec" onClick={conferir} disabled={!!andamento}>Conferir a cópia</button>
          <button data-grava className="link" onClick={escolher} disabled={!!andamento}>Trocar de pasta</button><button data-grava className="link perigo" onClick={soltar} disabled={!!andamento}>Desvincular</button></p>
          : <p className="linha"><button data-grava onClick={escolher} disabled={!!andamento}>Vincular uma pasta deste computador</button><span className="nota">Escolha uma pasta só para isso. O sistema cria dentro dela a pasta “EAR-backup”.</span></p>}
        {pasta && <label data-grava className="linha" style={{ gap: 6 }}><input type="checkbox" checked={auto} onChange={(e) => { definirAuto(e.target.checked); setAuto(e.target.checked) }} /> Copiar sozinho ao abrir o sistema neste computador, quando a última cópia tiver mais de 20 horas <span className="nota">(o navegador precisa manter a permissão da pasta; se pedir de novo, use “Copiar agora”).</span></label>}
      </> : <p className="linha"><button data-grava onClick={zip} disabled={!!andamento}>Baixar os dados em um arquivo .zip</button><span className="nota">Este navegador não grava em pastas. No Chrome ou no Edge do computador dá para vincular uma pasta e copiar também os anexos.</span></p>}
      {andamento && <p className="aviso">{andamento} · não feche esta aba até terminar.</p>}
      <p className="nota">A cópia traz dados pessoais e financeiros da empresa: guarde a pasta num computador com senha e, de preferência, com disco criptografado.</p>
    </div>
  )
}
