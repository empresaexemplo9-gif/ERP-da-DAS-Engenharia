import { useState } from 'react'
import { sb, q } from '../lib/sb'
import { useDados, Erro, Modal, brl, num, dataBR, dataHora, hojeISO, soma, Selo, STATUS_COMPRA, tentar, Carregando, avisar, confirmar, perguntar } from '../lib/util'
import { useApp } from '../App'
import { lerNFe } from '../lib/importar'
import { LeituraIA, aplicarLeitura } from '../lib/LeituraIA'
import { ligada } from '../lib/ferramentas'

// campos da nota lidos pela foto
const NOTA_CAB = [{ k: 'cnpj', l: 'CNPJ ou CPF do emitente', d: 'somente os dígitos' }, { k: 'razao', l: 'Razão social do emitente' }, { k: 'numero', l: 'Número do documento' }, { k: 'serie', l: 'Série' },
  { k: 'data_emissao', l: 'Data de emissão', t: 'd' }, { k: 'valor_total', l: 'Valor total do documento', t: 'n' }, { k: 'vencimento', l: 'Primeiro vencimento', t: 'd' }]
const NOTA_LIN = [{ k: 'descricao', l: 'Descrição do item' }, { k: 'quantidade', l: 'Quantidade', t: 'n' }, { k: 'unidade', l: 'Unidade' }, { k: 'valor_unit', l: 'Valor unitário', t: 'n' }]

const TOM = { rascunho: '', aguardando_engenheiro: 'alerta', aguardando_diretor: 'alerta', devolvida: 'ruim', aprovada: 'ok', programada: 'azul', paga: 'ok', cancelada: 'ruim' }
const itemVazio = () => ({ descricao: '', insumo_id: '', quantidade: 1, unidade: 'un', valor_unit: 0, servico: '', cc: '', deposito_id: '', equipamento_id: '', ocorrencia_id: '', frete_insumo_id: '' })

function Form({ compra, onClose, cad }) {
  const { obra, servicos, ccs } = useApp()
  const [c, setC] = useState(compra || { fornecedor_id: '', tipo_doc: 'NF-e', numero: '', serie: '', data_emissao: hojeISO(), obs: '', anexo_path: null })
  const [itens, setItens] = useState(compra?.compra_itens?.length ? compra.compra_itens.map((i) => ({ ...i, insumo_id: i.insumo_id || '', deposito_id: i.deposito_id || '' })) : [itemVazio()])
  const [parc, setParc] = useState(compra?.compra_parcelas?.length ? compra.compra_parcelas : [{ numero: 1, vencimento: '', valor: '' }])
  const [arq, setArq] = useState(null); const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const [forns, setForns] = useState(cad.fornecedores); const [nfe, setNfe] = useState(null)
  const [ia, setIa] = useState(false); const [leitura, setLeitura] = useState(null); const [todosMat, setTodosMat] = useState(false)
  // materiais ligados a cada serviço (Cadastros → Serviços): a lista de insumos acompanha o serviço do item e a de serviços, o insumo
  const sm = cad.materiais || []
  const insDe = (i) => { const ids = i.servico ? sm.filter((m) => m.servico === i.servico).map((m) => m.insumo_id) : []; return todosMat || !ids.length ? cad.insumos : cad.insumos.filter((x) => ids.includes(x.id) || x.id === i.insumo_id) }
  const servDe = (i) => { const cods = i.insumo_id ? sm.filter((m) => m.insumo_id === i.insumo_id).map((m) => m.servico) : []; return todosMat || !cods.length ? servicos : servicos.filter((s) => cods.includes(s.codigo) || s.codigo === i.servico) }
  // leitura da nota por foto: preenche o formulário para conferência; o serviço e o centro de custo continuam sendo escolha de quem lança
  const usarLeitura = async (d, leituraId, arquivo) => { const x = d.campos || {}; const dig = String(x.cnpj || '').replace(/\D/g, ''); const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[^a-z0-9]/g, '')
    const forn = dig ? forns.find((o) => String(o.cnpj || '').replace(/\D/g, '') === dig) : null
    setC((y) => ({ ...y, fornecedor_id: forn?.id || y.fornecedor_id, numero: x.numero || y.numero, serie: x.serie || y.serie, data_emissao: x.data_emissao || y.data_emissao }))
    if ((d.linhas || []).length) setItens(d.linhas.map((l) => { const ins = cad.insumos.find((o) => norm(o.descricao) === norm(l.descricao)); return { ...itemVazio(), descricao: String(l.descricao || '').slice(0, 200), quantidade: l.quantidade || 1, unidade: l.unidade || ins?.unidade || 'un', valor_unit: l.valor_unit || 0, insumo_id: ins?.id || '', cc: ins?.cc || '' } }))
    if (x.valor_total || x.vencimento) setParc([{ numero: 1, vencimento: x.vencimento || '', valor: x.valor_total ? Number(x.valor_total).toFixed(2) : '' }])
    if (arquivo && !arq) setArq(arquivo)
    setLeitura({ id: leituraId, dados: d }); setIa(false)
    avisar(forn || !dig ? 'Leitura aplicada. Confira os dados, escolha o serviço e o centro de custo de cada item e salve.' : `Leitura aplicada. O emitente (CNPJ ${x.cnpj}${x.razao ? ', ' + x.razao : ''}) não está no cadastro: use “+ cadastrar” ao lado de Fornecedor.`, forn || !dig ? 'ok' : 'info') }
  // lê o XML da NF-e e preenche fornecedor, número, data, itens e duplicatas; serviço e CC continuam sendo escolha de quem lança
  const lerXml = async (e) => {
    const f = e.target.files[0]; e.target.value = ''
    if (!f) return
    setErr(null)
    try {
      const x = lerNFe(await f.text())
      const cnpj = (v) => String(v || '').replace(/\D/g, '')
      let forn = forns.find((o) => cnpj(o.cnpj) && cnpj(o.cnpj) === x.emitente.cnpj)
      if (!forn) {
        if (!(await confirmar(`${x.emitente.nome} (CNPJ ${x.emitente.cnpj}) ainda não está no cadastro de fornecedores.`, { titulo: 'Cadastrar o fornecedor da nota?', ok: 'Cadastrar e continuar' }))) return
        forn = await q(sb.from('fornecedores').insert({ razao: x.emitente.nome, cnpj: x.emitente.cnpj }).select().single())
        setForns([...forns, forn].sort((a, b) => a.razao.localeCompare(b.razao)))
      }
      const norm = (s) => String(s || '').trim().toLowerCase()
      setC({ ...c, fornecedor_id: forn.id, tipo_doc: 'NF-e', numero: x.numero, serie: x.serie, data_emissao: x.data_emissao || c.data_emissao })
      setItens(x.itens.map((i) => { const ins = cad.insumos.find((o) => norm(o.descricao) === norm(i.descricao))
        return { ...itemVazio(), descricao: i.descricao.slice(0, 200), quantidade: i.quantidade, unidade: i.unidade, valor_unit: i.valor_unit, insumo_id: ins?.id || '', cc: ins?.cc || '' } }))
      setParc(x.parcelas.length ? x.parcelas.map((p, k) => ({ numero: k + 1, vencimento: p.vencimento, valor: p.valor.toFixed(2) })) : [{ numero: 1, vencimento: '', valor: x.total.toFixed(2) }])
      setArq(f); setNfe(x)
      avisar(`NF-e ${x.numero} lida: ${x.itens.length} item(ns), total de ${brl(x.total)}. Escolha o serviço e o centro de custo de cada item.`, 'ok')
    } catch (z) { setErr(z.message) }
  }
  const novoFornecedor = async () => { const r = await perguntar('Cadastrar fornecedor', [{ k: 'razao', label: 'Razão social', req: true }, { k: 'cnpj', label: 'CNPJ / CPF', req: true }], { msg: 'Cadastro rápido; os demais dados (banco, PIX, prazo) ficam em Cadastros → Fornecedores.', ok: 'Cadastrar' })
    if (!r) return
    tentar(async () => { const dig = r.cnpj.replace(/\D/g, ''); const ja = forns.find((o) => String(o.cnpj || '').replace(/\D/g, '') === dig)
      const f = ja || await q(sb.from('fornecedores').insert({ razao: r.razao.trim(), cnpj: r.cnpj.trim() }).select().single())
      if (!ja) setForns([...forns, f].sort((a, b) => a.razao.localeCompare(b.razao))); setC((x) => ({ ...x, fornecedor_id: f.id })); if (ja) avisar('Já havia um fornecedor com este CNPJ: ele foi selecionado.', 'info') }) }
  // rateio de um item entre serviços: divide a linha em duas pela porcentagem, mantendo o total
  const dividir = async (k) => { const i = itens[k]; const r = await perguntar('Dividir o item entre serviços', [{ k: 'pct', label: 'Percentual que vai para o outro serviço (%)', type: 'number', req: true, def: '50' }, { k: 'servico', label: 'Outro serviço', req: true, options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })) },
      { k: 'cc', label: 'Centro de custo', req: true, options: ccs.map((x) => ({ v: x.codigo, l: `${x.codigo} · ${x.nome}` })), def: i.cc || '' }], { msg: `${i.descricao || 'Item'}: a quantidade é repartida entre o serviço atual e o outro, pelo percentual informado. Repita para dividir em mais partes.`, ok: 'Dividir' })
    const p = Number(r?.pct); if (!r || !(p > 0 && p < 100)) return r && avisar('Informe um percentual entre 0 e 100.')
    const q2 = Math.round(Number(i.quantidade) * p) / 100
    setItens([...itens.slice(0, k), { ...i, quantidade: Math.round((Number(i.quantidade) - q2) * 1e6) / 1e6 }, { ...i, id: undefined, quantidade: q2, servico: r.servico, cc: r.cc, deposito_id: '' }, ...itens.slice(k + 1)]) }
  const paraTodos = (campo, v) => v && setItens(itens.map((i) => ({ ...i, [campo]: i[campo] || v })))
  const total = soma(itens, (i) => Math.round(i.quantidade * i.valor_unit * 100) / 100)
  const setItem = (k, campo, v) => setItens(itens.map((x, j) => {
    if (j !== k) return x
    const n = { ...x, [campo]: v }
    if (campo === 'insumo_id') { const ins = cad.insumos.find((i) => i.id === v); if (ins) Object.assign(n, { descricao: ins.descricao, unidade: ins.unidade, cc: ins.cc || n.cc }) }
    // peça ou serviço para um equipamento: o custo vai, por padrão, para o serviço onde o equipamento está alocado
    if (campo === 'equipamento_id') { const e = cad.equips.find((q) => q.id === v); n.ocorrencia_id = ''; if (e?.servico && !x.servico) n.servico = e.servico }
    return n
  }))
  const salvar = async (e) => {
    e.preventDefault(); setErr(null); setOcupado(true)
    try {
      const cab = { fornecedor_id: c.fornecedor_id, tipo_doc: c.tipo_doc, numero: c.numero.trim(), serie: (c.serie || '').trim(), data_emissao: c.data_emissao, obs: c.obs, competencia: c.competencia ? String(c.competencia).slice(0, 7) + '-01' : '', placa: c.placa || '', transporte: c.transporte || '' }
      if (!c.id && !c.anexo_path && !arq && !(await confirmar('Sem o arquivo da NF anexado, a compra não poderá ser enviada para aprovação. Você pode anexar depois, editando o rascunho.', { titulo: 'Salvar sem anexo?', ok: 'Salvar mesmo assim' }))) return
      // cabeçalho, itens e parcelas são gravados numa única transação no banco
      const id = await q(sb.rpc('compra_gravar', { p_id: c.id || null, p_obra: obra.id, p_cab: cab,
        p_itens: itens.map((i) => ({ insumo_id: i.insumo_id || '', descricao: i.descricao, quantidade: Number(i.quantidade), unidade: i.unidade, valor_unit: Number(i.valor_unit), servico: i.servico, cc: i.cc, deposito_id: i.deposito_id || '', equipamento_id: i.equipamento_id || '', ocorrencia_id: i.equipamento_id ? i.ocorrencia_id || '' : '', frete_insumo_id: i.frete_insumo_id || '' })),
        p_parcelas: parc.map((p) => ({ vencimento: p.vencimento, valor: Number(p.valor) })) }))
      if (arq) {
        if (arq.size > 15 * 1024 * 1024) throw new Error('Compra salva, mas o anexo passa de 15 MB e não foi enviado. Edite a compra e anexe um arquivo menor.')
        const caminho = `${obra.id}/${id}/${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
        const { error } = await sb.storage.from('anexos').upload(caminho, arq)
        if (error) throw new Error('Compra salva, mas o anexo não foi enviado (' + error.message + '). Edite a compra e anexe de novo.')
        await q(sb.from('compras').update({ anexo_path: caminho }).eq('id', id))
      }
      if (leitura) await aplicarLeitura(leitura.id, leitura.dados, 'compras', id)
      avisar('Compra salva como rascunho.', 'ok')
      onClose(true)
    } catch (x) { setErr(x.message) } finally { setOcupado(false) }
  }
  return (
    <Modal titulo={c.id ? 'Editar compra' : 'Nova compra'} onClose={() => onClose(false)} largo>
      <form onSubmit={salvar} className="form">
        {!c.id && <div className="cheio linha"><label data-grava className="botao sec" style={{ cursor: 'pointer' }}>Ler XML da NF-e<input type="file" accept=".xml,text/xml,application/xml" hidden onChange={lerXml} aria-label="XML da NF-e" /></label>
          {ligada('recurso:leitura_foto') && <button data-grava type="button" className="sec" onClick={() => setIa(true)}>Ler foto ou PDF da nota</button>}
          <small className="nota">{nfe ? `NF-e ${nfe.numero} de ${nfe.emitente.nome} · chave ${nfe.chave} · o XML fica anexado à compra.` : leitura ? 'Nota lida pela foto: confira os campos antes de salvar. O arquivo fica anexado à compra.' : 'Opcional: o XML preenche fornecedor, número, data, itens e vencimentos, e já fica como anexo. Sem XML, a foto ou o PDF da nota pode ser lido para você conferir.'}</small></div>}
        {ia && <LeituraIA tipo="nota" titulo="Leitura da nota por foto" campos={NOTA_CAB} linhas={NOTA_LIN} arquivo={arq && !nfe ? arq : null} onUsar={usarLeitura} onClose={() => setIa(false)} />}
        <label><span>Fornecedor * <button data-grava type="button" className="link" onClick={novoFornecedor}>+ cadastrar</button></span><select required value={c.fornecedor_id} onChange={(e) => setC({ ...c, fornecedor_id: e.target.value })}><option value="">—</option>{forns.map((f) => <option key={f.id} value={f.id}>{f.razao}</option>)}</select></label>
        <label><span>Tipo de documento *</span><select value={c.tipo_doc} onChange={(e) => setC({ ...c, tipo_doc: e.target.value })}>{['NF-e', 'NFS-e', 'Recibo', 'RPA', 'Fatura de locação', 'Guia de imposto'].map((t) => <option key={t}>{t}</option>)}</select></label>
        <label><span>Número *</span><input required value={c.numero} onChange={(e) => setC({ ...c, numero: e.target.value })} /></label>
        <label><span>Série {['NF-e', 'NFS-e'].includes(c.tipo_doc) ? '*' : ''}</span><input required={['NF-e', 'NFS-e'].includes(c.tipo_doc)} value={c.serie || ''} onChange={(e) => setC({ ...c, serie: e.target.value })} /></label>
        <label><span>Data de emissão * (define a competência, salvo se informar o mês de custo)</span><input type="date" required value={c.data_emissao} onChange={(e) => setC({ ...c, data_emissao: e.target.value })} /></label>
        <label><span>Mês de custo</span><input type="month" value={c.competencia ? String(c.competencia).slice(0, 7) : ''} onChange={(e) => setC({ ...c, competencia: e.target.value })} aria-label="Mês de custo" /><small>Em branco = mês da emissão. Informe quando a nota chegou depois do fechamento do mês ou pertence a outro mês.</small></label>
        <label><span>Caminhão da entrega (placa)</span><input value={c.placa || ''} onChange={(e) => setC({ ...c, placa: e.target.value.toUpperCase() })} /></label>
        <label><span>Transporte do material</span><select value={c.transporte || ''} onChange={(e) => setC({ ...c, transporte: e.target.value })}><option value="">Não informado</option><option value="fornecedor">Do fornecedor (material posto na obra)</option><option value="obra">Contratado pela obra (frete à parte)</option></select><small>Por conta do fornecedor, a nota não entra no frete esperado. Material que chegou por ticket é juntado à nota em Estoque › Entradas por ticket.</small></label>
        <label><span>Arquivo da NF (PDF ou XML) {c.anexo_path ? '· já anexado' : arq && nfe ? '· ' + arq.name : '*'}</span><input type="file" accept=".pdf,.xml,image/*" onChange={(e) => setArq(e.target.files[0] || null)} /></label>
        <label className="cheio"><span>Justificativa da compra *</span><textarea required value={c.obs} onChange={(e) => setC({ ...c, obs: e.target.value })} /></label>
        <div className="cheio rolagem"><h4>Itens</h4>
          {sm.length > 0 && <p className="nota">{todosMat ? 'Mostrando todos os insumos e serviços. ' : 'Com o serviço escolhido, a lista de insumos mostra só os materiais ligados a ele; com o insumo escolhido, a de serviços mostra só os que usam esse material (Cadastros → Serviços). '}<button type="button" className="link" onClick={() => setTodosMat(!todosMat)}>{todosMat ? 'Mostrar só os ligados' : 'Mostrar todos'}</button></p>}<table>
          <thead><tr><th>Insumo</th><th>Descrição *</th><th>Qtd *</th><th>Un</th><th>Valor unit. *</th><th className="dir">Total</th><th>Serviço *</th><th>CC *</th><th>Depósito</th><th>Equipamento</th><th>Frete de</th><th /></tr></thead>
          <tbody>{itens.map((i, k) => <tr key={k}>
            <td><select value={i.insumo_id} onChange={(e) => setItem(k, 'insumo_id', e.target.value)} aria-label="Insumo"><option value="">(livre)</option>{insDe(i).map((x) => <option key={x.id} value={x.id}>{x.codigo}</option>)}</select></td>
            <td><input type="text" style={{ textAlign: 'left', minWidth: 160 }} required value={i.descricao} onChange={(e) => setItem(k, 'descricao', e.target.value)} aria-label="Descrição" /></td>
            <td><input type="number" step="any" required value={i.quantidade} onChange={(e) => setItem(k, 'quantidade', e.target.value)} aria-label="Quantidade" /></td>
            <td><input type="text" style={{ minWidth: 50 }} value={i.unidade} onChange={(e) => setItem(k, 'unidade', e.target.value)} aria-label="Unidade" /></td>
            <td><input type="number" step="any" required value={i.valor_unit} onChange={(e) => setItem(k, 'valor_unit', e.target.value)} aria-label="Valor unitário" /></td>
            <td className="dir">{brl(i.quantidade * i.valor_unit)}</td>
            <td><select required value={i.servico} onChange={(e) => setItem(k, 'servico', e.target.value)} aria-label="Serviço"><option value="">—</option>{servDe(i).map((s) => <option key={s.codigo}>{s.codigo}</option>)}</select></td>
            <td><select required value={i.cc} onChange={(e) => setItem(k, 'cc', e.target.value)} style={{ maxWidth: 190 }} aria-label="CC"><option value="">—</option>{ccs.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nome}</option>)}</select></td>
            <td>{cad.insumos.find((x) => x.id === i.insumo_id)?.estoque ? <select value={i.deposito_id} onChange={(e) => setItem(k, 'deposito_id', e.target.value)} aria-label="Depósito de destino" style={{ maxWidth: 140 }}><option value="">(escolha o depósito)</option>{cad.depositos.map((d) => <option key={d.id} value={d.id}>{d.nome}</option>)}</select> : <small className="nota">—</small>}</td>
            <td><select value={i.equipamento_id || ''} onChange={(e) => setItem(k, 'equipamento_id', e.target.value)} aria-label="Equipamento de destino" style={{ maxWidth: 130 }} title="Peça, serviço ou diesel destinado a um equipamento"><option value="">—</option>{cad.equips.map((e) => <option key={e.id} value={e.id}>{e.codigo}</option>)}</select>
              {i.equipamento_id && (cad.ocs || []).some((o) => o.equipamento_id === i.equipamento_id) && <select value={i.ocorrencia_id || ''} onChange={(e) => setItem(k, 'ocorrencia_id', e.target.value)} aria-label="Ocorrência do equipamento" style={{ maxWidth: 130, marginTop: 4 }} title="Liga a peça ou o serviço à ocorrência mecânica"><option value="">(sem ocorrência)</option>{cad.ocs.filter((o) => o.equipamento_id === i.equipamento_id).map((o) => <option key={o.id} value={o.id}>{String(o.descricao).slice(0, 40)}</option>)}</select>}</td>
            <td><select value={i.frete_insumo_id || ''} onChange={(e) => setItem(k, 'frete_insumo_id', e.target.value)} aria-label="Frete do material" style={{ maxWidth: 130 }} title="Marque quando este item é o frete de um material: entra no custo do material posto na obra"><option value="">—</option>{cad.insumos.map((x) => <option key={x.id} value={x.id}>{x.descricao}</option>)}</select></td>
            <td style={{ whiteSpace: 'nowrap' }}><button data-grava type="button" className="link" title="Ratear este item entre dois serviços" onClick={() => dividir(k)}>dividir</button>{itens.length > 1 && <button data-grava type="button" className="link perigo" onClick={() => setItens(itens.filter((_, j) => j !== k))}>✕</button>}</td>
          </tr>)}
            <tr className="total"><td colSpan="5"><button data-grava type="button" className="sec" onClick={() => setItens([...itens, itemVazio()])}>+ Item</button></td><td className="dir">{brl(total)}</td>
              <td><select value="" onChange={(e) => paraTodos('servico', e.target.value)} aria-label="Serviço para os itens em branco" title="Preenche o serviço dos itens que ainda estão em branco"><option value="">↑ em branco</option>{servicos.map((s) => <option key={s.codigo}>{s.codigo}</option>)}</select></td>
              <td><select value="" onChange={(e) => paraTodos('cc', e.target.value)} style={{ maxWidth: 190 }} aria-label="CC para os itens em branco" title="Preenche o centro de custo dos itens que ainda estão em branco"><option value="">↑ em branco</option>{ccs.map((x) => <option key={x.codigo} value={x.codigo}>{x.codigo} · {x.nome}</option>)}</select></td>
              <td colSpan="3" /></tr></tbody>
        </table></div>
        <div className="cheio"><h4>Parcelas e vencimentos (só para o financeiro e o fluxo de caixa)</h4>
          {parc.map((p, k) => <div className="linha" key={k} style={{ marginTop: 6 }}>
            <span>{k + 1}ª</span><input type="date" required value={p.vencimento} onChange={(e) => setParc(parc.map((x, j) => (j === k ? { ...x, vencimento: e.target.value } : x)))} aria-label="Vencimento" />
            <input type="number" step="any" required placeholder="Valor" value={p.valor} onChange={(e) => setParc(parc.map((x, j) => (j === k ? { ...x, valor: e.target.value } : x)))} aria-label="Valor da parcela" />
            {parc.length > 1 && <button data-grava type="button" className="link perigo" onClick={() => setParc(parc.filter((_, j) => j !== k))}>✕</button>}
          </div>)}
          <div className="linha" style={{ marginTop: 6 }}><button data-grava type="button" className="sec" onClick={() => setParc([...parc, { vencimento: '', valor: '' }])}>+ Parcela</button>
            <button data-grava type="button" className="link" onClick={() => setParc(parc.map((p) => ({ ...p, valor: (total / parc.length).toFixed(2) })))}>Dividir {brl(total)} igualmente</button>
            <span className={Math.abs(soma(parc, (p) => p.valor) - total) > 0.005 ? 'neg' : 'pos'}>Soma das parcelas: {brl(soma(parc, (p) => p.valor))}</span></div>
        </div>
        <Erro msg={err} />
        <div className="form-acoes"><button type="button" className="sec" onClick={() => onClose(false)}>Cancelar</button><button data-grava disabled={ocupado}>Salvar rascunho</button></div>
      </form>
    </Modal>
  )
}

export default function Compras() {
  const { obra, eh, obras } = useApp()
  const [filtro, setFiltro] = useState(''); const [todas, setTodas] = useState(false); const [form, setForm] = useState(null); const [ver, setVer] = useState(null)
  const lanca = eh('diretor', 'engenheiro', 'controller', 'adm', 'adm_equip')
  const { dados, erro, recarregar } = useDados(async () => {
    let c = sb.from('compras').select('*, fornecedores(razao), compra_itens(*), compra_parcelas(*), compra_eventos(*)').order('data_emissao', { ascending: false }).limit(500)
    if (!todas) c = c.eq('obra_id', obra.id)
    if (filtro) c = c.eq('status', filtro)
    const [equips, compras, fornecedores, insumos, depositos] = await Promise.all([sb.from('equipamentos').select('id, codigo, descricao, servico').eq('ativo', true).order('codigo').then(async (r) => {
      // o ADM da obra não lê o cadastro de frota, mas precisa destinar a peça ou o serviço ao equipamento: usa a mesma lista curta das requisições
      if (r.data?.length) return r.data
      const op = await sb.rpc('req_opcoes', { p_obra: obra.id }); return op.data?.equipamentos || [] }),q(c), q(sb.from('fornecedores').select('*').order('razao')), q(sb.from('insumos').select('*').order('codigo')), q(sb.from('depositos').select('*').eq('obra_id', obra.id).eq('ativo', true).order('nome'))])
    const [ocs, materiais] = await Promise.all([sb.from('ocorrencias').select('id, equipamento_id, descricao').eq('obra_id', obra.id).eq('status', 'aberta').then((r) => r.data || []), sb.from('servico_materiais').select('servico, insumo_id').then((r) => r.data || [])])
    return { compras, fornecedores, insumos, depositos, equips, ocs, materiais }
  }, [obra.id, filtro, todas])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const total = (c) => soma(c.compra_itens, (i) => i.valor_total)
  const acao = async (c, a, pedeMotivo) => {
    let motivo = null
    if (pedeMotivo) {
      const dev = a === 'devolver'
      const r = await perguntar(dev ? 'Devolver compra' : 'Cancelar compra', [{ k: 'motivo', label: 'Motivo', type: 'textarea', req: true }],
        { msg: `${c.tipo_doc} ${c.numero} · ${c.fornecedores?.razao || ''}. O motivo fica registrado no histórico.`, ok: dev ? 'Devolver' : 'Cancelar compra', cancelar: 'Voltar', perigo: !dev })
      if (!r) return
      motivo = r.motivo
    }
    tentar(() => q(sb.rpc('compra_transicao', { p_id: c.id, p_acao: a, p_motivo: motivo })), () => { setVer(null); recarregar() })
  }
  const abrirAnexo = (c) => tentar(async () => { const { data, error } = await sb.storage.from('anexos').createSignedUrl(c.anexo_path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  const botoes = (c) => {
    const b = []
    if (['rascunho', 'devolvida'].includes(c.status) && lanca) b.push(['Editar', () => setForm(c)], ['Enviar para aprovação', () => acao(c, 'enviar')], ['Cancelar compra', () => acao(c, 'cancelar', true)])
    if (c.status === 'aguardando_engenheiro' && eh('engenheiro', 'diretor')) b.push(['Aprovar (1º nível)', () => acao(c, 'aprovar')], ['Devolver', () => acao(c, 'devolver', true)])
    if (c.status === 'aguardando_diretor' && eh('diretor')) b.push(['Aprovar (2º nível)', () => acao(c, 'aprovar')], ['Devolver', () => acao(c, 'devolver', true)])
    return b
  }
  const porObra = todas ? Object.entries(dados.compras.reduce((a, c) => ({ ...a, [c.obra_id]: (a[c.obra_id] || 0) + total(c) }), {})) : []

  return (
    <section className="bloco">
      <div className="bloco-topo"><h3>Compras</h3>
        <select value={filtro} onChange={(e) => setFiltro(e.target.value)} aria-label="Situação"><option value="">Todas as situações</option>{Object.entries(STATUS_COMPRA).map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
        {eh('diretor', 'financeiro') && <label className="linha"><input type="checkbox" checked={todas} onChange={(e) => setTodas(e.target.checked)} /> Todas as obras</label>}
        {eh('engenheiro', 'diretor') && <button className="sec" onClick={() => { setFiltro(eh('diretor') ? 'aguardando_diretor' : 'aguardando_engenheiro'); if (eh('diretor')) setTodas(true) }}>Minhas aprovações</button>}
        {lanca && <button data-grava onClick={() => setForm({})}>+ Nova compra</button>}
      </div>
      <p className="nota">O custo entra no mês da data de emissão assim que a compra é enviada, marcado como pendente até a aprovação do engenheiro e do diretor. O vencimento serve só ao financeiro.</p>
      {todas && <div className="linha">{porObra.map(([id, v]) => <Selo key={id} tom="azul">{obras.find((o) => o.id === id)?.codigo}: {brl(v)}</Selo>)}</div>}
      <div className="rolagem"><table>
        <thead><tr>{todas && <th>Obra</th>}<th>Emissão</th><th>Fornecedor</th><th>Documento</th><th className="dir">Valor</th><th>Situação</th><th>Lançado por</th><th /></tr></thead>
        <tbody>
          {dados.compras.map((c) => <tr key={c.id} className="clicavel" onClick={() => setVer(c)}>
            {todas && <td>{obras.find((o) => o.id === c.obra_id)?.codigo}</td>}
            <td>{dataBR(c.data_emissao)}</td><td>{c.fornecedores?.razao}</td><td>{c.tipo_doc} {c.numero}</td><td className="dir">{brl(total(c))}</td>
            <td><Selo tom={TOM[c.status]}>{STATUS_COMPRA[c.status]}</Selo></td><td>{c.criado_por_nome}</td><td className="acoes">Abrir</td></tr>)}
          {!dados.compras.length && <tr><td colSpan="8" className="vazio">Nenhuma compra.</td></tr>}
        </tbody>
      </table></div>
      {form && <Form compra={form.id ? form : null} cad={dados} onClose={(ok) => { setForm(null); setVer(null); ok && recarregar() }} />}
      {ver && !form && <Modal titulo={`${ver.tipo_doc} ${ver.numero} · ${ver.fornecedores?.razao}`} onClose={() => setVer(null)} largo>
        <div className="linha"><Selo tom={TOM[ver.status]}>{STATUS_COMPRA[ver.status]}</Selo><span>Emissão {dataBR(ver.data_emissao)}</span><b>{brl(total(ver))}</b>
          {ver.anexo_path ? <button className="link" onClick={() => abrirAnexo(ver)}>Abrir anexo da NF</button> : <Selo tom="ruim">sem anexo</Selo>}</div>
        <p>{ver.obs}</p>{ver.motivo && <p className="aviso">Motivo registrado: {ver.motivo}</p>}
        <table><thead><tr><th>Item</th><th className="dir">Qtd</th><th className="dir">Valor unit.</th><th className="dir">Total</th><th>Serviço</th><th>CC</th></tr></thead><tbody>
          {ver.compra_itens.map((i) => <tr key={i.id}><td>{i.descricao}</td><td className="dir">{num(i.quantidade, 4)} {i.unidade}</td><td className="dir">{brl(i.valor_unit)}</td><td className="dir">{brl(i.valor_total)}</td><td>{i.servico}</td><td>{i.cc}</td></tr>)}</tbody></table>
        <table><thead><tr><th>Parcela</th><th>Vencimento</th><th className="dir">Valor</th><th>Pago em</th></tr></thead><tbody>
          {ver.compra_parcelas.sort((a, b) => a.numero - b.numero).map((p) => <tr key={p.id}><td>{p.numero}ª</td><td>{dataBR(p.vencimento)}</td><td className="dir">{brl(p.valor)}</td><td>{dataBR(p.pago_em)}</td></tr>)}</tbody></table>
        <h4>Histórico</h4>
        <table><tbody>{ver.compra_eventos.sort((a, b) => a.id - b.id).map((e) => <tr key={e.id}><td>{dataHora(e.em)}</td><td>{e.usuario_nome}</td><td>{STATUS_COMPRA[e.de]} → {STATUS_COMPRA[e.para]}</td><td>{e.motivo || ''}</td></tr>)}
          {!ver.compra_eventos.length && <tr><td className="vazio">Sem movimentações.</td></tr>}</tbody></table>
        {['aprovada', 'programada'].includes(ver.status) && <p className="nota">Programação e pagamento das parcelas são feitos pelo financeiro, na tela “Financeiro”.</p>}
        <div className="form-acoes">{botoes(ver).map(([l, f]) => <button data-grava key={l} className={/Devolver|Cancelar|Editar/.test(l) ? 'sec' : ''} onClick={f}>{l}</button>)}</div>
      </Modal>}
    </section>
  )
}
