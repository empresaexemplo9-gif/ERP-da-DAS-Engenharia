import { useEffect, useState } from 'react'
import { Marca } from '../App'
import { sb, q } from '../lib/sb'
import { Erro, Carregando, Selo, num, dataHora } from '../lib/util'

// Página pública: o dono do equipamento valida ou contesta o checklist pelo link, sem login.
export default function Validar({ token }) {
  const [d, setD] = useState(undefined); const [com, setCom] = useState(''); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const carregar = () => q(sb.rpc('chk_publico', { p_token: token })).then(setD).catch((e) => { setErr(e.message); setD(null) })
  useEffect(() => { carregar() /* eslint-disable-next-line */ }, [token])
  const responder = async (aceito) => { if (ocupado) return
    setErr(null); setOcupado(true)
    try { await q(sb.rpc('chk_responder', { p_token: token, p_aceito: aceito, p_comentario: com })); await carregar() } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  // fotos do checklist: links temporários entregues por uma função do servidor, só para quem tem o link de validação
  const [fotos, setFotos] = useState(null); const [errFotos, setErrFotos] = useState(null)
  const verFotos = async () => { setErrFotos(null)
    try { const { data, error } = await sb.functions.invoke('chk-fotos', { body: { token } }); if (error) throw new Error(error.message); if (data?.erro) throw new Error(data.erro); setFotos(data?.fotos || []) }
    catch { setErrFotos('Não foi possível carregar as fotos agora. Peça-as ao responsável pelos equipamentos da obra.') } }
  const T = { entrada: 'entrada na obra', saida: 'saída da obra' }
  return (
    <div className="login"><div className="cartao" style={{ width: 'min(560px, 100%)' }}>
      <Marca sub="Checklist de equipamento" /><div className="faixa" />
      {d === undefined ? <Carregando /> : !d ? <><h1>Link inválido</h1><p>Este link de validação não existe ou o checklist ainda não foi finalizado. Peça um novo link à obra.</p><Erro msg={err} /></> : <>
        <h1>Checklist de {T[d.tipo]}</h1>
        <p><b>{d.equipamento}</b><br />{d.obra}</p>
        <table><tbody>
          <tr><td>Data e hora</td><td>{dataHora(d.data_hora)}</td></tr><tr><td>Horímetro / odômetro</td><td>{num(d.medidor)}</td></tr><tr><td>Tanque</td><td>{d.tanque}</td></tr>
          <tr><td>{d.tipo === 'entrada' ? 'Veio de' : 'Vai para'}</td><td>{d.origem_destino}</td></tr><tr><td>Feito por</td><td>{d.feito_por}</td></tr>
          <tr><td>Acessórios</td><td>{Object.entries(d.acessorios || {}).map(([a, v]) => `${a}: ${v ? 'sim' : 'não'}`).join(' · ') || '—'}</td></tr>
          <tr><td>Itens verificados</td><td>{d.itens} · {d.fotos} foto(s) registradas na obra</td></tr></tbody></table>
        <h4>Itens NÃO OK</h4>
        {d.nao_ok.length ? <ul>{d.nao_ok.map((i, k) => <li key={k}><b>{i.grupo}:</b> {i.descricao}{i.obs ? ` — ${i.obs}` : ''}</li>)}</ul> : <p>Nenhum item com problema.</p>}
        {d.obs && <p className="nota">Observações: {d.obs}</p>}
        {Number(d.fotos) > 0 && <div style={{ margin: '10px 0' }}>
          {fotos === null ? <button type="button" className="sec" onClick={verFotos}>Ver as {d.fotos} foto(s) do checklist</button>
            : fotos.length ? <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(140px, 1fr))', gap: 8 }}>{fotos.map((f, i) => <a key={i} href={f.url} target="_blank" rel="noopener noreferrer" title={f.tipo || 'foto'}><img src={f.url} alt={'Foto ' + (i + 1) + (f.tipo ? ' · ' + f.tipo : '')} style={{ width: '100%', height: 110, objectFit: 'cover', borderRadius: 6 }} /></a>)}</div>
              : <p className="nota">As fotos não estão disponíveis.</p>}
          {errFotos && <p className="nota">{errFotos}</p>}
          {fotos && fotos.length > 0 && <small>Toque numa foto para abrir em tamanho real. Os links valem por 10 minutos; recarregue a página para renovar.</small>}</div>}
        {d.validacao === 'pendente' ? <>
          <label><span>Comentário (obrigatório para contestar)</span><textarea value={com} onChange={(e) => setCom(e.target.value)} /></label>
          <Erro msg={err} />
          <div className="linha"><button disabled={ocupado} onClick={() => responder(true)}>Validar checklist</button><button className="perigo" disabled={ocupado} onClick={() => responder(false)}>Contestar</button></div>
          </> : <>
          <p><Selo tom={d.validacao === 'validado' ? 'ok' : d.validacao === 'contestado' ? 'ruim' : ''}>{d.validacao === 'validado' ? 'Validado' : d.validacao === 'contestado' ? 'Contestado' : 'Validado por falta de resposta no prazo'}</Selo>{d.respondido_em ? ' em ' + dataHora(d.respondido_em) : ''}</p>
          {d.comentario && <p>Seu comentário: {d.comentario}</p>}<p className="nota">Obrigado. A obra foi informada da sua resposta.</p></>}
      </>}
    </div></div>
  )
}
