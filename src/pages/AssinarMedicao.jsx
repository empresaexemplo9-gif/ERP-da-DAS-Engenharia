import { useEffect, useState } from 'react'
import { Marca } from '../App'
import { sb, q } from '../lib/sb'
import { Erro, Carregando, Selo, brl, dataHora } from '../lib/util'
import { DocMedicao, imprimirMedicao, periodoBR } from './MedTerceiro'

// Página pública: o terceiro confere a medição e assina ou contesta pelo link, sem login.
export default function AssinarMedicao({ token }) {
  const [d, setD] = useState(undefined); const [f, setF] = useState({ nome: '', doc: '', com: '', li: false }); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false); const [contestar, setContestar] = useState(false)
  const carregar = () => q(sb.rpc('terc_medicao_publica', { p_token: token })).then(setD).catch((e) => { setErr(e.message); setD(null) })
  useEffect(() => { carregar() /* eslint-disable-next-line */ }, [token])
  const responder = async (aceito) => { if (ocupado) return
    setErr(null)
    if (aceito && !f.li) return setErr('Marque que conferiu e concorda com a medição.')
    setOcupado(true)
    try { await q(sb.rpc('terc_medicao_assinar', { p_token: token, p_aceito: aceito, p_nome: f.nome, p_doc: f.doc, p_comentario: f.com || null })); await carregar() } catch (x) { setErr(x.message) } finally { setOcupado(false) } }
  const a = d?.assin || {}
  return (
    <div className="login"><div className="cartao" style={{ width: 'min(980px, 100%)' }}>
      <Marca sub="Medição de terceiro" /><div className="faixa" />
      {d === undefined ? <Carregando /> : !d ? <><h1>Link inválido</h1><p>Este link não existe mais ou a medição foi cancelada. Peça um novo link à obra.</p><Erro msg={err} /></> : <>
        <h1>Medição de {periodoBR(d.cab.ini, d.cab.fim)}</h1>
        <p><b>{d.cab.fornecedor}</b><br />{d.cab.obra}{d.cab.equipamento ? ' · ' + d.cab.equipamento : ''}<br />Valor a pagar: <b>{brl(d.totais.liquido)}</b></p>
        {a.situacao !== 'desatualizada' && <><DocMedicao d={d} />
        <div className="linha"><button type="button" className="sec" onClick={() => imprimirMedicao(d)}>Imprimir ou salvar em PDF</button></div></>}
        {a.situacao === 'aguardando' ? <>
          <h4>Sua resposta</h4>
          <label><span>Nome completo de quem assina</span><input value={f.nome} onChange={(e) => setF({ ...f, nome: e.target.value })} autoComplete="name" /></label>
          <label><span>CPF ou CNPJ</span><input value={f.doc} onChange={(e) => setF({ ...f, doc: e.target.value })} inputMode="numeric" placeholder="Só números ou com pontuação" /></label>
          {!contestar && <label className="linha" style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}><input type="checkbox" checked={f.li} onChange={(e) => setF({ ...f, li: e.target.checked })} style={{ width: 'auto' }} />
            <span style={{ fontSize: 13.5 }}>Conferi as quantidades, os descontos e o valor a pagar desta medição e concordo.</span></label>}
          {contestar && <label><span>O que está em desacordo</span><textarea value={f.com} onChange={(e) => setF({ ...f, com: e.target.value })} /></label>}
          <Erro msg={err} />
          {!contestar ? <div className="linha"><button disabled={ocupado} onClick={() => responder(true)}>Assinar a medição</button><button className="sec perigo" disabled={ocupado} onClick={() => { setErr(null); setContestar(true) }}>Não concordo</button></div>
            : <div className="linha"><button className="perigo" disabled={ocupado} onClick={() => responder(false)}>Enviar contestação</button><button className="sec" disabled={ocupado} onClick={() => { setErr(null); setContestar(false) }}>Voltar</button></div>}
          <p className="nota">A assinatura eletrônica registra seu nome, o documento informado, a data, a hora e o endereço de rede, e fica vinculada ao código de verificação {d.codigo}. Se a obra alterar a medição, a assinatura deixa de valer e um novo link é enviado.</p>
        </> : a.situacao === 'aceita' ? <>
          <p><Selo tom="ok">Assinada</Selo> por {a.aceite_nome}{a.aceite_doc ? ` (${a.aceite_doc})` : ''} em {dataHora(a.aceite_em)}</p>
          <p className="nota">{a.andamento === 'aprovada' ? `A obra aprovou a medição em ${dataHora(a.aprovado_em)} e o pagamento foi encaminhado ao financeiro.` : a.andamento === 'em_aprovacao' ? 'A medição está em aprovação na obra.' : 'Obrigado. A obra foi avisada e a medição segue para aprovação.'}</p>
        </> : a.situacao === 'contestada' ? <>
          <p><Selo tom="ruim">Contestada</Selo> em {dataHora(a.contestado_em)}</p><p>{a.contestacao}</p><p className="nota">A obra foi avisada e vai revisar a medição. Você receberá um novo link.</p>
        </> : <p className="aviso">A obra está revisando esta medição. Aguarde o novo aviso para conferir e assinar a versão atual.</p>}
      </>}
    </div></div>
  )
}
