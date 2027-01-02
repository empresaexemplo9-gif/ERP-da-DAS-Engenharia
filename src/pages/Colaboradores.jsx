import { useState } from 'react'
import { sb, q, todos } from '../lib/sb'
import { Crud } from '../lib/Crud'
import { useDados, Erro, Modal, Carregando, Selo, brl, dataBR, hojeISO, mesAnteriorISO, tentar, avisar, confirmar, perguntar, baixarCSV } from '../lib/util'
import { useApp } from '../App'
import { lerPlanilha, numBR, dataISO } from '../lib/importar'
import { pedirMotivo, excluirMotivo } from '../lib/Crud'
import { abasDe, abaValida, SemAbas, ligada } from '../lib/ferramentas'

export const DOCS = ['CPF', 'Título de eleitor', 'Certidão de alistamento militar ou reservista', 'Cartão cidadão, PIS/PASEP ou inscrição no INSS', 'RG',
  'Certidão de nascimento ou de casamento', 'Comprovante de residência', 'Comprovante de escolaridade', 'Dependentes: RG ou certidão e CPF de cada um',
  'Cartão da conta bancária para crédito do salário', 'Carteira de trabalho', 'CNH', 'Cartão de vacina atualizado (tétano e febre amarela)', '2 fotos 3×4']
const CONDICIONAIS = [3, 9, 12]
// listas completas: o servidor devolve no máximo 1.000 linhas por consulta, então busca página a página até esgotar (a consulta precisa de ordem estável)
export { todos }   // mora em lib/sb; fica reexportado aqui para as telas de pessoal que já importam deste arquivo
// consulta com lista de ids em lotes, para não estourar o tamanho do endereço nem o limite de linhas
export const emLotes = async (ids, monta, n = 50) => (await Promise.all(Array.from({ length: Math.ceil(ids.length / n) }, (_, i) => q(monta(ids.slice(i * n, i * n + n)))))).flat()
const SIT = { em_levantamento: ['Em levantamento', 'alerta'], enviada_dp: ['Em registro no DP', 'azul'], devolvida: ['Devolvida', 'ruim'], ativo: ['Ativo', 'ok'], desligado: ['Desligado', ''] }

function Ficha({ col, cad, onClose }) {
  const { obra, obras, eh, servicos } = useApp()
  const vePriv = eh('diretor', 'dp', 'adm')
  const novo = !col
  const [c, setC] = useState(col || { nome: '', funcao_id: '', equipe_id: '', servico: '', tipo: 'direto', inicio_previsto: hojeISO(), alojado: false })
  const [pv, setPv] = useState(col?.priv || { cpf: '', salario: '', dependentes: 0, banco: '', adicional: 'nenhum', insalubridade_grau: null, banco_codigo: '', agencia: '', conta: '', conta_dv: '', pix_tipo: '', pix_chave: '' })
  const [docs, setDocs] = useState(col?.docs || [])
  const [err, setErr] = useState(null); const [ocupado, setOcupado] = useState(false)
  const editavel = vePriv && (novo || ['em_levantamento', 'devolvida'].includes(c.situacao) || eh('dp', 'diretor'))
  const doc = (n) => docs.find((d) => d.doc === n)
  const faltam = DOCS.filter((_, i) => !(doc(i + 1)?.path || doc(i + 1)?.nao_aplica)).length

  const salvar = async (e) => {
    e.preventDefault(); if (ocupado) return
    setErr(null); setOcupado(true)
    try {
      const f = cad.funcoes.find((x) => x.id === c.funcao_id)
      const reg = { nome: c.nome.trim(), funcao_id: c.funcao_id || null, equipe_id: c.equipe_id || null, servico: c.servico, tipo: f?.tipo || c.tipo, inicio_previsto: c.inicio_previsto || null, empresa: c.empresa || null, alojado: !!c.alojado, alojamento_id: c.alojado ? c.alojamento_id || null : null }
      let id = c.id
      // depois de enviada ao DP, a obra só altera equipe, serviço de custo e alojamento: o restante (e os dados privados) é do DP
      if (id && !editavel) { await q(sb.from('colaboradores').update({ equipe_id: reg.equipe_id, servico: reg.servico, alojado: reg.alojado, alojamento_id: reg.alojamento_id }).eq('id', id)); avisar('Equipe, serviço e alojamento salvos.', 'ok'); onClose(true, id); return }
      if (id) await q(sb.from('colaboradores').update(reg).eq('id', id))
      else id = (await q(sb.from('colaboradores').insert({ ...reg, obra_id: obra.id }).select().single())).id
      await q(sb.from('colaborador_privado').upsert({ colaborador_id: id, cpf: pv.cpf || null, ctps_numero: pv.ctps_numero || null, ctps_serie: pv.ctps_serie || null, nascimento: pv.nascimento || null, sexo: pv.sexo || null, endereco: pv.endereco || null, cep: pv.cep || null, municipio_uf: pv.municipio_uf || null, salario: Number(pv.salario) || 0, dependentes: Number(pv.dependentes) || 0, banco: pv.banco || null, banco_codigo: pv.banco_codigo || null, agencia: pv.agencia || null, conta: pv.conta || null, conta_dv: pv.conta_dv || null, pix_tipo: pv.pix_tipo || null, pix_chave: pv.pix_tipo && pv.pix_tipo !== 'cpf_cnpj' ? pv.pix_chave || null : null,
        adicional: pv.adicional || 'nenhum', insalubridade_grau: pv.adicional === 'insalubridade' ? Number(pv.insalubridade_grau) || 20 : null }))
      avisar(novo ? 'Admissão aberta. Agora anexe os documentos do checklist.' : 'Dados salvos.', 'ok'); onClose(true, id)
    } catch (x) { setErr(x.message) } finally { setOcupado(false) }
  }
  const recarregarDocs = async () => setDocs(await q(sb.from('admissao_docs').select('*').eq('colaborador_id', c.id)))
  const anexar = (n, arq) => arq && tentar(async () => {
    if (arq.size > 10 * 1024 * 1024) throw new Error('Arquivo acima de 10 MB.')
    const caminho = `${c.obra_id}/${c.id}/doc${n}-${Date.now()}-${arq.name.replace(/[^\w.\-]/g, '_')}`
    const { error } = await sb.storage.from('pessoal').upload(caminho, arq); if (error) throw new Error(error.message)
    await q(sb.from('admissao_docs').upsert({ colaborador_id: c.id, doc: n, path: caminho, nao_aplica: false }))
  }, recarregarDocs)
  const naoAplica = (n, v) => tentar(() => q(sb.from('admissao_docs').upsert({ colaborador_id: c.id, doc: n, path: doc(n)?.path || null, nao_aplica: v })), recarregarDocs)
  const abrir = (d) => tentar(async () => { const { data, error } = await sb.storage.from('pessoal').createSignedUrl(d.path, 300); if (error) throw new Error(error.message); window.open(data.signedUrl, '_blank', 'noopener') })
  const fluxo = (acao, dados, ok) => tentar(() => q(sb.rpc('colaborador_transicao', { p_id: c.id, p_acao: acao, p_dados: dados || {} })), () => onClose(true), ok)
  const finalizar = async () => { const r = await perguntar('Finalizar admissão', [{ k: 'chapa', label: 'Matrícula (chapa)', req: true }, { k: 'admissao', label: 'Data de admissão', type: 'date', req: true, def: c.inicio_previsto || hojeISO() }, { k: 'recibo', label: 'Recibo do eSocial', req: true }],
    { msg: 'Registre a admissão no eSocial e informe os dados abaixo. O colaborador fica ativo na obra, pronto para o ponto.', ok: 'Finalizar admissão' }); r && fluxo('finalizar', r, 'Admissão finalizada: colaborador ativo.') }
  const devolver = async () => { const r = await perguntar('Devolver admissão à obra', [{ k: 'motivo', label: 'O que falta ou está errado', type: 'textarea', req: true }], { ok: 'Devolver' }); r && fluxo('devolver', r) }
  const desligar = async () => { const r = await perguntar('Desligar colaborador', [{ k: 'demissao', label: 'Data de demissão', type: 'date', req: true, def: hojeISO() }, { k: 'recibo', label: 'Recibo do eSocial (desligamento)', req: true }, { k: 'motivo', label: 'Observação', type: 'textarea' }],
    { msg: 'Depois da data de demissão o colaborador não recebe mais ponto. O registro no eSocial é feito fora do sistema: informe aqui o número do recibo.', ok: 'Desligar', perigo: true }); r && fluxo('desligar', r) }
  const pedirDemissao = async () => { const r = await perguntar('Pedir a demissão ao DP', [{ k: 'motivo', label: 'Motivo do pedido', type: 'textarea', req: true }],
    { msg: 'O DP é avisado e faz o desligamento. Até lá o colaborador segue ativo e recebendo ponto.', ok: 'Enviar pedido' }); r && fluxo('pedir_demissao', r, 'Pedido de demissão enviado ao DP.') }
  const transferir = async () => { const eqs = await q(sb.from('equipes').select('id, nome, obra_id').eq('ativo', true).order('nome')).catch(() => [])
    const r = await perguntar('Transferir para outra obra', [{ k: 'obra_id', label: 'Obra de destino', req: true, def: c.transf_pedida_obra || undefined, options: obras.filter((o) => o.id !== c.obra_id).map((o) => ({ v: o.id, l: `${o.codigo} · ${o.nome}` })) },
    { k: 'data', label: 'A partir de (hoje ou data passada)', type: 'date', req: true, def: hojeISO() },
    { k: 'equipe_id', label: 'Equipe na obra de destino', options: eqs.filter((e) => e.obra_id !== c.obra_id).map((e) => ({ v: e.id, l: `${obras.find((o) => o.id === e.obra_id)?.codigo || ''} · ${e.nome}` })) }], { msg: 'O ponto da obra atual precisa estar lançado só até a véspera. A folha do mês sai pela obra de destino, e o custo é dividido entre as duas obras pelos dias de ponto de cada uma. As duas obras são avisadas e a transferência fica no histórico.', ok: 'Transferir' })
    r && fluxo('transferir', r, 'Colaborador transferido.') }
  // a obra pede a transferência; quem transfere é o DP (mesmo modelo do pedido de demissão)
  const pedirTransferencia = async () => { const r = await perguntar('Pedir a transferência ao DP', [{ k: 'obra_id', label: 'Obra de destino', req: true, options: obras.filter((o) => o.id !== c.obra_id).map((o) => ({ v: o.id, l: `${o.codigo} · ${o.nome}` })) }, { k: 'motivo', label: 'Motivo do pedido', type: 'textarea', req: true }],
    { msg: 'O DP é avisado e faz a transferência, sem nova admissão. Até lá o colaborador segue nesta obra e recebendo ponto aqui.', ok: 'Enviar pedido' }); r && fluxo('pedir_transferencia', r, 'Pedido de transferência enviado ao DP.') }
  const adiantar = async () => { const r = await perguntar('Adiantamento salarial', [{ k: 'mes', label: 'Folha em que será descontado', type: 'month', req: true, def: hojeISO().slice(0, 7) }, { k: 'valor', label: 'Valor (R$)', type: 'number', req: true }, { k: 'data', label: 'Data do pagamento', type: 'date', req: true, def: hojeISO() }],
    { msg: 'Gera um título a pagar ao colaborador no financeiro e o desconto na folha do mês. Limite de 40% do salário por mês.', ok: 'Lançar adiantamento' }); if (!r) return
    tentar(() => q(sb.rpc('adiantamento_lancar', { p_colab: c.id, p_comp: r.mes + '-01', p_valor: Number(r.valor), p_data: r.data })), null, 'Adiantamento lançado: título no financeiro e desconto na folha.') }
  // rascunhos dos eventos de admissão (S-2200) e desligamento (S-2299) para conferência com o sistema de folha; nada é transmitido daqui
  const baixarXml = (nome, corpo) => { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob(['<?xml version="1.0" encoding="UTF-8"?>\n<!-- RASCUNHO para conferência: gerado pelo EAR, não transmitido. O envio ao eSocial é feito pelo sistema de folha homologado. -->\n' + corpo], { type: 'application/xml' })); a.download = nome; document.body.appendChild(a); a.click(); a.remove() }
  const esc = (v) => String(v ?? '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;'); const dig = (v) => String(v || '').replace(/\D/g, '')
  const esocialAdm = () => tentar(async () => { const p = col.priv || {}; const fn = cad.funcoes.find((f) => f.id === c.funcao_id); const emp = await q(sb.from('empresa').select('cnpj').limit(1))
    const falta = [[dig(p.cpf).length === 11, 'CPF'], [p.nascimento, 'data de nascimento'], [p.sexo, 'sexo'], [p.endereco && p.cep && p.municipio_uf, 'endereço, CEP e município/UF'], [dig(fn?.cbo).length === 6, 'CBO da função (Cadastros › Funções)'], [c.admissao, 'data de admissão'], [Number(p.salario) > 0, 'salário']].filter(([ok]) => !ok).map(([, n]) => n)
    if (falta.length) throw new Error('Para gerar o rascunho de admissão faltam: ' + falta.join('; ') + '.')
    baixarXml(`esocial_S2200_rascunho_${c.chapa || 'admissao'}.xml`, `<eSocial>\n  <evtAdmissao>\n    <ideEmpregador><tpInsc>1</tpInsc><nrInsc>${dig(emp[0]?.cnpj).slice(0, 8)}</nrInsc></ideEmpregador>\n    <trabalhador><cpfTrab>${dig(p.cpf)}</cpfTrab><nmTrab>${esc(c.nome)}</nmTrab><sexo>${p.sexo}</sexo>\n      <nascimento><dtNascto>${p.nascimento}</dtNascto></nascimento>\n      <endereco><brasil><dscLograd>${esc(p.endereco)}</dscLograd><cep>${dig(p.cep)}</cep><municipioUf>${esc(p.municipio_uf)}</municipioUf></brasil></endereco>\n    </trabalhador>\n    <vinculo><matricula>${esc(c.chapa)}</matricula><tpRegTrab>1</tpRegTrab><tpRegPrev>1</tpRegPrev>\n      <infoRegimeTrab><infoCeletista><dtAdm>${c.admissao}</dtAdm><tpAdmissao>1</tpAdmissao></infoCeletista></infoRegimeTrab>\n      <infoContrato><nmCargo>${esc(fn?.nome)}</nmCargo><CBOCargo>${dig(fn?.cbo)}</CBOCargo><codCateg>101</codCateg>\n        <remuneracao><vrSalFx>${Number(p.salario).toFixed(2)}</vrSalFx><undSalFixo>5</undSalFixo></remuneracao><duracao><tpContr>1</tpContr></duracao></infoContrato>\n    </vinculo>\n  </evtAdmissao>\n</eSocial>\n`) }, null, 'Rascunho de admissão gerado. Ele não é transmitido ao eSocial por aqui.')
  const esocialDeslig = async () => { const r = await perguntar('Rascunho de desligamento para o eSocial', [{ k: 'mot', label: 'Código do motivo de desligamento (tabela 19 do eSocial)', req: true, dica: 'Ex.: 02 sem justa causa por iniciativa do empregador; 07 pedido de demissão.' }], { ok: 'Gerar rascunho' }); if (!r) return
    tentar(async () => { const p = col.priv || {}; const emp = await q(sb.from('empresa').select('cnpj').limit(1)); if (dig(p.cpf).length !== 11 || !c.demissao) throw new Error('Faltam o CPF ou a data de demissão.')
      baixarXml(`esocial_S2299_rascunho_${c.chapa || 'desligamento'}.xml`, `<eSocial>\n  <evtDeslig>\n    <ideEmpregador><tpInsc>1</tpInsc><nrInsc>${dig(emp[0]?.cnpj).slice(0, 8)}</nrInsc></ideEmpregador>\n    <ideVinculo><cpfTrab>${dig(p.cpf)}</cpfTrab><matricula>${esc(c.chapa)}</matricula></ideVinculo>\n    <infoDeslig><mtvDeslig>${esc(r.mot)}</mtvDeslig><dtDeslig>${c.demissao}</dtDeslig></infoDeslig>\n  </evtDeslig>\n</eSocial>\n`) }, null, 'Rascunho de desligamento gerado. As verbas rescisórias saem da tela de férias, 13º e rescisão.') }
  const excluir = async () => { const m = await pedirMotivo('Esta admissão em levantamento será excluída.', 'Excluir admissão'); m && tentar(() => excluirMotivo('colaboradores', c.id, m), () => onClose(true)) }

  return (
    <Modal titulo={novo ? 'Nova admissão' : `${c.chapa ? c.chapa + ' · ' : ''}${c.nome}`} onClose={() => onClose(false)} largo>
      {!novo && <div className="linha"><Selo tom={SIT[c.situacao][1]}>{SIT[c.situacao][0]}</Selo>
        {c.admissao && <span>Admissão {dataBR(c.admissao)}</span>}{c.demissao && <span>Demissão {dataBR(c.demissao)}</span>}{c.situacao === 'enviada_dp' && c.dp_conferida_em && <span>Documentação conferida por {c.dp_conferida_por} em {dataBR(c.dp_conferida_em.slice(0, 10))}: em registro</span>}{c.esocial_recibo && <span>eSocial {c.esocial_recibo}</span>}{c.esocial_recibo_deslig && <span>eSocial do desligamento {c.esocial_recibo_deslig}</span>}</div>}
      {c.situacao === 'ativo' && c.transf_pedida_em && <p className="aviso">Transferência pedida pela obra em {dataBR(c.transf_pedida_em)} por {c.transf_pedida_por}, para {obras.find((o) => o.id === c.transf_pedida_obra)?.codigo || 'outra obra'}: {c.transf_pedida_motivo}</p>}
      {c.situacao === 'ativo' && c.demissao_pedida_em && <p className="aviso">Demissão pedida pela obra em {dataBR(c.demissao_pedida_em)} por {c.demissao_pedida_por}: {c.demissao_pedida_motivo}</p>}
      {c.motivo && <p className="aviso">{c.situacao === 'devolvida' ? 'Devolvida pelo DP: ' : ''}{c.motivo}</p>}
      <form className="form" onSubmit={salvar}>
        <label><span>Nome completo *</span><input required disabled={!editavel} value={c.nome} onChange={(e) => setC({ ...c, nome: e.target.value })} /></label>
        <label><span>Função *</span><select required disabled={!editavel} value={c.funcao_id || ''} onChange={(e) => { const f = cad.funcoes.find((x) => x.id === e.target.value); setC({ ...c, funcao_id: e.target.value }); if (f && !pv.salario) setPv({ ...pv, salario: f.salario_ref || '' }) }}>
          <option value="">—</option>{cad.funcoes.map((f) => <option key={f.id} value={f.id}>{f.nome}</option>)}</select></label>
        <label><span>Equipe</span><select disabled={!vePriv} value={c.equipe_id || ''} onChange={(e) => setC({ ...c, equipe_id: e.target.value })}><option value="">—</option>{cad.equipes.map((x) => <option key={x.id} value={x.id}>{x.nome}</option>)}</select></label>
        <label><span>Serviço de custo *</span><select required disabled={!vePriv} value={c.servico} onChange={(e) => setC({ ...c, servico: e.target.value })}><option value="">—</option>{servicos.map((s) => <option key={s.codigo} value={s.codigo}>{s.codigo} · {s.nome}</option>)}</select></label>
        <label><span>Data prevista de início</span><input type="date" disabled={!editavel} value={c.inicio_previsto || ''} onChange={(e) => setC({ ...c, inicio_previsto: e.target.value })} /></label>
        <label><span>Empresa do registro</span><input disabled={!editavel} value={c.empresa || ''} onChange={(e) => setC({ ...c, empresa: e.target.value })} placeholder="Em branco = a própria empresa" /></label>
        <label style={{ flexDirection: 'row', alignItems: 'center', gap: 8 }}><input type="checkbox" disabled={!vePriv} checked={!!c.alojado} onChange={(e) => setC({ ...c, alojado: e.target.checked })} /> Alojado</label>
        {c.alojado && <label><span>Alojamento</span><select disabled={!vePriv} value={c.alojamento_id || ''} onChange={(e) => setC({ ...c, alojamento_id: e.target.value })}><option value="">(não informado)</option>{(cad.alojamentos || []).map((a) => <option key={a.id} value={a.id}>{a.descricao}</option>)}</select></label>}
        {vePriv && <>
          <label><span>CPF *</span><input disabled={!editavel} value={pv.cpf || ''} onChange={(e) => setPv({ ...pv, cpf: e.target.value })} /><small>Obrigatório para enviar a admissão ao DP.</small></label>
          <label><span>Carteira de trabalho · número</span><input disabled={!editavel} value={pv.ctps_numero || ''} onChange={(e) => setPv({ ...pv, ctps_numero: e.target.value })} /></label>
          <label><span>Carteira de trabalho · série</span><input disabled={!editavel} value={pv.ctps_serie || ''} onChange={(e) => setPv({ ...pv, ctps_serie: e.target.value })} /></label>
          <label><span>Data de nascimento</span><input type="date" disabled={!editavel} value={pv.nascimento || ''} onChange={(e) => setPv({ ...pv, nascimento: e.target.value })} /></label>
          <label><span>Sexo</span><select disabled={!editavel} value={pv.sexo || ''} onChange={(e) => setPv({ ...pv, sexo: e.target.value })}><option value="">—</option><option value="M">Masculino</option><option value="F">Feminino</option></select></label>
          <label><span>Endereço (rua, número, bairro)</span><input disabled={!editavel} value={pv.endereco || ''} onChange={(e) => setPv({ ...pv, endereco: e.target.value })} /></label>
          <label><span>CEP</span><input disabled={!editavel} value={pv.cep || ''} onChange={(e) => setPv({ ...pv, cep: e.target.value })} /></label>
          <label><span>Município / UF</span><input disabled={!editavel} value={pv.municipio_uf || ''} onChange={(e) => setPv({ ...pv, municipio_uf: e.target.value })} placeholder="Cidade/UF" /></label>
          <label><span>Salário *</span><input type="number" step="any" min="0" required disabled={!editavel} value={pv.salario} onChange={(e) => setPv({ ...pv, salario: e.target.value })} /></label>
          <label><span>Dependentes (IRRF)</span><input type="number" min="0" disabled={!editavel} value={pv.dependentes} onChange={(e) => setPv({ ...pv, dependentes: e.target.value })} /></label>
          <label><span>Conta para crédito do salário</span><input disabled={!editavel} value={pv.banco || ''} onChange={(e) => setPv({ ...pv, banco: e.target.value })} /></label>
          <label><span>Código do banco (3 dígitos)</span><input disabled={!editavel} value={pv.banco_codigo || ''} maxLength="3" pattern="[0-9]{3}" onChange={(e) => setPv({ ...pv, banco_codigo: e.target.value })} aria-label="Código do banco" /><small>Para o arquivo de pagamento. Ex.: 001, 237, 341.</small></label>
          <label><span>Agência (sem dígito)</span><input disabled={!editavel} value={pv.agencia || ''} onChange={(e) => setPv({ ...pv, agencia: e.target.value })} aria-label="Agência" /></label>
          <label><span>Conta e dígito</span><span style={{ display: 'flex', gap: 6 }}><input disabled={!editavel} value={pv.conta || ''} onChange={(e) => setPv({ ...pv, conta: e.target.value })} aria-label="Conta" /><input disabled={!editavel} value={pv.conta_dv || ''} maxLength="1" style={{ width: 56 }} onChange={(e) => setPv({ ...pv, conta_dv: e.target.value })} aria-label="Dígito da conta" /></span></label>
          <label><span>Chave PIX</span><span style={{ display: 'flex', gap: 6 }}><select disabled={!editavel} value={pv.pix_tipo || ''} onChange={(e) => setPv({ ...pv, pix_tipo: e.target.value })} aria-label="Tipo de chave PIX" style={{ maxWidth: 150 }}>
            <option value="">Sem PIX</option><option value="cpf_cnpj">CPF</option><option value="telefone">Telefone</option><option value="email">E-mail</option><option value="aleatoria">Aleatória</option></select>
            {pv.pix_tipo && pv.pix_tipo !== 'cpf_cnpj' && <input required disabled={!editavel} value={pv.pix_chave || ''} onChange={(e) => setPv({ ...pv, pix_chave: e.target.value })} aria-label="Chave PIX" />}</span><small>Com chave PIX, o arquivo de pagamento usa PIX em vez de crédito em conta ou TED.</small></label>
          <label><span>Adicional</span><select disabled={!editavel} value={pv.adicional || 'nenhum'} onChange={(e) => setPv({ ...pv, adicional: e.target.value, insalubridade_grau: e.target.value === 'insalubridade' ? pv.insalubridade_grau || 20 : null })} aria-label="Adicional">
            <option value="nenhum">Nenhum</option><option value="insalubridade">Insalubridade</option><option value="periculosidade">Periculosidade (30% do salário)</option></select><small>Conforme o laudo (LTCAT/PPRA). Os dois não se acumulam.</small></label>
          {pv.adicional === 'insalubridade' && <label><span>Grau de insalubridade *</span><select disabled={!editavel} value={pv.insalubridade_grau || 20} onChange={(e) => setPv({ ...pv, insalubridade_grau: Number(e.target.value) })} aria-label="Grau de insalubridade">
            <option value="10">Mínimo · 10%</option><option value="20">Médio · 20%</option><option value="40">Máximo · 40%</option></select></label>}
        </>}
        <Erro msg={err} />
        {vePriv && !editavel && <p className="nota">Admissão já enviada ao DP: a obra altera só equipe, serviço de custo e alojamento. Salário, conta, PIX e documentos são alterados pelo DP.</p>}
        {vePriv && <div className="form-acoes"><button data-grava disabled={ocupado}>{novo ? 'Abrir admissão' : editavel ? 'Salvar dados' : 'Salvar equipe, serviço e alojamento'}</button></div>}
      </form>
      {!novo && vePriv && <>
        <h4>Checklist de documentos admissionais {faltam ? <Selo tom="alerta">faltam {faltam}</Selo> : <Selo tom="ok">completo</Selo>}</h4>
        <div className="rolagem"><table><tbody>
          {DOCS.map((nome, i) => { const n = i + 1, d = doc(n); const podeNA = CONDICIONAIS.includes(n) || eh('dp', 'diretor')
            return <tr key={n}><td>{n}. {nome}</td>
              <td>{d?.path ? <button className="link" onClick={() => abrir(d)}>Abrir anexo</button> : d?.nao_aplica ? <Selo>não se aplica</Selo> : <Selo tom="ruim">falta</Selo>}</td>
              <td className="acoes">{c.situacao !== 'desligado' && <>
                <input type="file" accept=".pdf,image/*" aria-label={'Anexar ' + nome} style={{ maxWidth: 210 }} onChange={(e) => anexar(n, e.target.files[0])} />
                {podeNA && <label className="linha" style={{ display: 'inline-flex', marginLeft: 8 }}><input data-edita type="checkbox" checked={!!d?.nao_aplica} onChange={(e) => naoAplica(n, e.target.checked)} /> não se aplica</label>}</>}</td></tr> })}
        </tbody></table></div>
      </>}
      {!novo && <div className="form-acoes">
        {['em_levantamento', 'devolvida'].includes(c.situacao) && vePriv && <><button data-grava className="link perigo" onClick={excluir}>Excluir admissão</button>
          <button data-grava onClick={() => fluxo('enviar', {}, 'Admissão enviada ao DP.')}>Enviar ao DP</button></>}
        {c.situacao === 'enviada_dp' && eh('dp', 'diretor') && <>{!c.dp_conferida_em && <button data-grava className="sec" onClick={() => fluxo('conferir', {}, 'Documentação conferida. A admissão fica em registro até a finalização.')}>Documentação conferida</button>}<button data-grava className="sec" onClick={devolver}>Devolver à obra</button><button data-grava onClick={finalizar}>Finalizar admissão</button></>}
        {c.situacao === 'ativo' && eh('adm', 'engenheiro', 'diretor') && <button data-grava className="sec" onClick={pedirDemissao}>Pedir demissão ao DP</button>}
        {['ativo', 'desligado'].includes(c.situacao) && eh('dp', 'diretor') && <button className="sec" onClick={esocialAdm}>Admissão para o eSocial (rascunho)</button>}
        {c.situacao === 'desligado' && eh('dp', 'diretor') && <button className="sec" onClick={esocialDeslig}>Desligamento para o eSocial (rascunho)</button>}
        {c.situacao === 'ativo' && eh('dp', 'diretor') && <button data-grava className="sec" onClick={adiantar}>Adiantamento salarial</button>}
        {c.situacao === 'ativo' && eh('dp', 'diretor') && obras.length > 1 && <button data-grava className="sec" onClick={transferir}>Transferir de obra</button>}
        {c.situacao === 'ativo' && eh('adm', 'engenheiro') && !c.transf_pedida_em && <button data-grava className="sec" onClick={pedirTransferencia}>Pedir transferência ao DP</button>}
        {c.situacao === 'ativo' && eh('dp', 'diretor') && <button data-grava className="perigo" onClick={desligar}>Desligar</button>}
      </div>}
    </Modal>
  )
}

// carga inicial: quem já trabalha na obra entra ativo, sem passar pelo fluxo de admissão (só DP ou diretor)
const IMP = [['chapa', 'Chapa'], ['nome', 'Nome'], ['funcao', 'Função'], ['tipo', 'Tipo (direto ou indireto)'], ['servico', 'Serviço'], ['equipe', 'Equipe'], ['admissao', 'Admissão'], ['salario', 'Salário'], ['cpf', 'CPF']]
const chaveImp = (t) => String(t || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9]/g, '')
async function importarColab(arq, obra, recarregar) {
  if (!arq) return
  try {
    const linhas = await lerPlanilha(arq); if (linhas.length < 2) throw new Error('A planilha precisa da linha de títulos e de ao menos uma linha de dados.')
    const cab = linhas[0].map(chaveImp); const pos = IMP.map(([k, l]) => cab.findIndex((h) => h === chaveImp(l) || h === chaveImp(k) || h === chaveImp(l.split(' (')[0])))
    const falt = IMP.filter(([k], i) => ['chapa', 'nome', 'servico', 'admissao', 'salario', 'cpf'].includes(k) && pos[i] < 0).map(([, l]) => l)
    if (falt.length) throw new Error('Faltam na planilha as colunas: ' + falt.join(', ') + '. Baixe o modelo para ver os títulos.')
    const regs = linhas.slice(1).filter((l) => l.some((v) => String(v || '').trim() !== '')).map((l, n) => { const r = {}
      IMP.forEach(([k], i) => { let v = pos[i] < 0 ? '' : String(l[pos[i]] ?? '').trim()
        if (k === 'salario') { v = numBR(v); if (v == null || isNaN(v)) throw new Error(`Linha ${n + 2}: o salário não é um número.`) }
        if (k === 'admissao') { v = dataISO(v); if (!v) throw new Error(`Linha ${n + 2}: a admissão não é uma data.`) }
        r[k] = v })
      return r })
    if (!(await confirmar(`${regs.length} colaborador(es) entram como ATIVOS em ${obra.codigo}, sem passar pelo fluxo de admissão. Use só para quem já trabalha na obra. Se alguma linha estiver errada, nada é gravado.`, { titulo: 'Carga inicial de colaboradores', ok: 'Importar' }))) return
    const n = await q(sb.rpc('colaboradores_importar', { p_obra: obra.id, p_linhas: regs })); avisar(`${n} colaborador(es) importado(s).`, 'ok'); recarregar()
  } catch (x) { avisar(x.message, 'erro') }
}

export default function Colaboradores() {
  const { obra, eh, servicos } = useApp()
  const vePriv = eh('diretor', 'dp', 'adm')
  const abas = abasDe('colaboradores', { rel: eh('diretor', 'dp', 'engenheiro') }); const [abaEsc, setAba] = useState('col'); const aba = abaValida(abas, abaEsc); const [ficha, setFicha] = useState(null); const [filtro, setFiltro] = useState('')
  const { dados, erro, recarregar } = useDados(async () => {
    const [cols, equipes, funcoes, cfg] = await Promise.all([
      todos(() => sb.from('colaboradores').select('*').eq('obra_id', obra.id).order('nome').order('id')), q(sb.from('equipes').select('*').eq('obra_id', obra.id).order('nome')),
      q(sb.from('funcoes').select('*').order('nome')), q(sb.from('ponto_config').select('*').eq('obra_id', obra.id).maybeSingle()),
    ])
    const ids = cols.map((c) => c.id)
    const [priv, docs] = vePriv && ids.length ? await Promise.all([emLotes(ids, (l) => sb.from('colaborador_privado').select('*').in('colaborador_id', l)), emLotes(ids, (l) => sb.from('admissao_docs').select('*').in('colaborador_id', l))]) : [[], []]
    const alojamentos = await sb.from('alojamentos').select('id, descricao').eq('obra_id', obra.id).order('descricao').then((r) => r.data || [])
    return { cols: cols.map((c) => ({ ...c, priv: priv.find((p) => p.colaborador_id === c.id), docs: docs.filter((d) => d.colaborador_id === c.id) })), equipes, funcoes, cfg, alojamentos }
  }, [obra.id])
  if (erro) return <Erro msg={erro} />
  if (!dados) return <Carregando />
  const lista = dados.cols.filter((c) => !filtro || c.situacao === filtro)
  const cfgCampo = (k, l, t = 'number', dica) => <label key={k}><span>{l}</span><input data-edita type={t} step="any" disabled={!eh('diretor', 'dp')} defaultValue={dados.cfg?.[k] ?? ''} key={k + dados.cfg?.[k]}
    onBlur={(e) => String(e.target.value) !== String(dados.cfg?.[k] ?? '') && tentar(() => q(sb.from('ponto_config').update({ [k]: e.target.value === '' ? null : t === 'number' ? Number(e.target.value) : e.target.value }).eq('obra_id', obra.id)), recarregar, 'Configuração salva.')} />{dica && <small>{dica}</small>}</label>

  if (!abas.length) return <SemAbas />
  return (
    <>
      <div className="abas">{abas.map(([id, l]) => <button key={id} className={aba === id ? 'ativo' : ''} onClick={() => setAba(id)}>{l}</button>)}</div>
      {aba === 'col' && <section className="bloco">
        <div className="bloco-topo"><h3>Colaboradores de {obra.codigo}</h3>
          <select value={filtro} onChange={(e) => setFiltro(e.target.value)} aria-label="Situação"><option value="">Todas as situações</option>{Object.entries(SIT).map(([v, [l]]) => <option key={v} value={v}>{l}</option>)}</select>
          {vePriv && <button data-grava onClick={() => setFicha({})}>+ Nova admissão</button>}
          {eh('dp', 'diretor') && ligada('recurso:importar_planilha') && <><button data-grava className="link" onClick={() => baixarCSV('modelo_colaboradores.csv', IMP.map((c) => c[1]), [])}>Baixar modelo</button><label data-grava className="botao sec">Carga inicial por planilha<input type="file" accept=".xlsx,.csv,.txt" hidden onChange={(e) => { importarColab(e.target.files[0], obra, recarregar); e.target.value = '' }} aria-label="Importar colaboradores" /></label></>}</div>
        <p className="nota">A obra levanta os documentos e envia ao DP; o DP registra no eSocial, informa a matrícula e devolve o colaborador ativo. Só colaborador ativo recebe ponto.</p>
        <div className="rolagem"><table>
          <thead><tr><th>Chapa</th><th>Nome</th><th>Função</th><th>Equipe</th><th>Serviço</th><th>Admissão</th>{vePriv && <th className="dir">Salário</th>}<th>Documentos</th><th>Situação</th><th /></tr></thead>
          <tbody>{lista.map((c) => { const falt = 14 - c.docs.filter((d) => d.path || d.nao_aplica).length
            return <tr key={c.id} className="clicavel" onClick={() => setFicha(c)}><td>{c.chapa || '—'}</td><td>{c.nome}</td><td>{dados.funcoes.find((f) => f.id === c.funcao_id)?.nome || '—'}</td>
              <td>{dados.equipes.find((e) => e.id === c.equipe_id)?.nome || '—'}</td><td>{c.servico}</td><td>{dataBR(c.admissao)}</td>{vePriv && <td className="dir">{brl(c.priv?.salario)}</td>}
              <td>{!vePriv ? '—' : c.situacao === 'ativo' || c.situacao === 'desligado' ? <Selo tom="ok">ok</Selo> : falt ? <Selo tom="alerta">faltam {falt}</Selo> : <Selo tom="ok">completo</Selo>}</td>
              <td><Selo tom={SIT[c.situacao][1]}>{SIT[c.situacao][0]}</Selo></td><td className="acoes">Abrir</td></tr> })}
            {!lista.length && <tr><td colSpan="10" className="vazio">Nenhum colaborador.</td></tr>}</tbody>
        </table></div>
      </section>}
      {aba === 'rel' && <PrevistoPago obra={obra} />}
      {aba === 'eq' && <Crud table="equipes" titulo="Equipes da obra" filter={{ obra_id: obra.id }} order="nome" podeEditar={vePriv} aoMudar={recarregar} cols={[
        { k: 'nome', label: 'Equipe', req: true },
        { k: 'tipo', label: 'Tipo', type: 'select', options: ['Administração', 'Apoio obra', 'Central de equipamentos', 'Laboratório', 'Manutenção', 'Produção', 'Topografia', 'Vigilância', 'Zeladoria'].map((v) => ({ v, l: v })) },
        { k: 'servico', label: 'Serviço principal', type: 'select', options: servicos.map((s) => ({ v: s.codigo, l: `${s.codigo} · ${s.nome}` })), dica: 'A equipe é a frente de serviço escolhida na produção.' },
        { k: 'setor', label: 'Setor', lista: ['ADM', 'CHF', 'ALMOX', 'CTL', 'TOP', 'LAB', 'OFC', 'FIS', 'CIPA', 'TERRAP'], hide: true, dica: 'Setor da equipe (o mesmo usado no custo indireto do planejamento).' },
        { k: 'encarregado', label: 'Encarregado' }, { k: 'tem_he', label: 'Equipe tem hora extra', type: 'bool', def: true }, { k: 'noturno_pct', label: 'Adicional noturno próprio (%)', type: 'number', hide: true, dica: 'Em branco = percentual da obra. Use para regra própria da equipe (vigilância, por exemplo).' },
        { k: 'escala', label: 'Escala', type: 'select', req: true, def: 'normal', options: [{ v: 'normal', l: 'Normal (carga da obra)' }, { v: '12x36', l: '12 × 36 (vigilância)' }], dica: '12 × 36: jornada de 12 h em qualquer dia, descanso em qualquer dia, sem hora extra em domingo e feriado.' },
        { k: 'prod_ini', label: 'Produtividade · início', type: 'time', hide: true }, { k: 'prod_fim', label: 'Produtividade · fim', type: 'time', hide: true, dica: 'Horário em que a equipe produz; sai na folha de ponto impressa.' }, { k: 'ativo', label: 'Ativa', type: 'bool', def: true }]} />}
      {aba === 'fer' && <><p className="nota">Em feriado a carga é zero e toda hora trabalhada é extra a 100%. Feriados nacionais (sem obra) são cadastrados pelo DP ou pelo diretor.</p>
        <Crud table="feriados" titulo="Feriados" order="data" podeEditar={vePriv} consulta={(c) => c.or(`obra_id.is.null,obra_id.eq.${obra.id}`)} defaults={eh('adm') ? { obra_id: obra.id } : {}} cols={[
          { k: 'data', label: 'Data', type: 'date', req: true }, { k: 'nome', label: 'Feriado', req: true },
          ...(eh('adm') ? [] : [{ k: 'obra_id', label: 'Abrangência', type: 'select', options: [{ v: obra.id, l: 'Só ' + obra.codigo }], fmt: (v) => (v ? 'Só ' + obra.codigo : 'Nacional'), dica: 'Em branco = nacional.' }])]} /></>}
      {aba === 'cfg' && <section className="bloco"><div className="bloco-topo"><h3>Regras do ponto de {obra.codigo}</h3></div>
        <p className="nota">O ponto registra sempre as horas reais. As extras do dia são separadas em “dentro do limite” e “acima do limite”; nada é cortado. As mudanças valem a partir da data abaixo: os dias anteriores continuam com a configuração antiga, mesmo se forem relançados.</p>
        <div className="form">
          {cfgCampo('vigente_desde', 'As próximas mudanças valem a partir de', 'date', 'Em branco: valem para os períodos de ponto ainda abertos; os já enviados ou fechados seguem a regra antiga. Preencha antes de mudar os campos. O dia de início do período não tem vigência.')}
          {cfgCampo('dia_inicio', 'Dia de início do período', 'number', '26 = período de 26 a 25. Use 1 para mês civil.')}
          {cfgCampo('carga_util', 'Carga em dia útil (h)')}{cfgCampo('carga_sabado', 'Carga no sábado (h)')}
          <label><span>Carga por dia da semana (h)</span><span className="linha">{['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'].map((d, i) => <input data-edita key={d + (dados.cfg?.carga_dias?.[i] ?? '')} type="number" step="any" min="0" style={{ width: 62 }} placeholder={d} title={d} aria-label={'Carga de ' + d} disabled={!eh('diretor', 'dp')}
            defaultValue={dados.cfg?.carga_dias?.[i] ?? ''} onBlur={(e) => { const atual = dados.cfg?.carga_dias || [0, dados.cfg.carga_util, dados.cfg.carga_util, dados.cfg.carga_util, dados.cfg.carga_util, dados.cfg.carga_util, dados.cfg.carga_sabado]
              if (e.target.value === '' || Number(e.target.value) === Number(atual[i]) && dados.cfg?.carga_dias) return; const n = atual.map(Number); n[i] = Number(e.target.value)
              tentar(() => q(sb.from('ponto_config').update({ carga_dias: n }).eq('obra_id', obra.id)), recarregar, 'Carga por dia salva.') }} />)}</span>
            <small>Em branco = usa as cargas de dia útil e sábado acima. Ex.: 9 h de segunda a quinta e 8 h na sexta.</small></label>
          <label><span>Banco de horas por dia da semana (h)</span><span className="linha">{['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'].map((d, i) => <input data-edita key={'b' + d + (dados.cfg?.banco_dias?.[i] ?? '')} type="number" step="any" min="0" style={{ width: 62 }} placeholder={d} title={d} aria-label={'Banco de horas de ' + d} disabled={!eh('diretor', 'dp')}
            defaultValue={Number(dados.cfg?.banco_dias?.[i]) || ''} onBlur={(e) => { const atual = (dados.cfg?.banco_dias || [0, 0, 0, 0, 0, 0, 0]).map(Number); const v = Number(e.target.value) || 0; if (v === atual[i]) return; atual[i] = v
              tentar(() => q(sb.from('ponto_config').update({ banco_dias: atual.some((x) => x > 0) ? atual : null }).eq('obra_id', obra.id)), recarregar, 'Banco de horas por dia salvo.') }} />)}</span>
            <small>Em branco = não usa. Preenchido: as primeiras horas extras do dia (até este número) vão para o banco de horas em vez de serem pagas. Ex.: 3,5 no sábado. Vale para dia trabalhado normal, não para domingo, feriado ou folga trabalhada.</small></label>
          {cfgCampo('limite_he', 'Limite diário de hora extra (h)', 'number', 'Padrão de 2 h (CLT, art. 59).')}
          {cfgCampo('limite_he_sabado', 'Limite de hora extra no sábado (h)', 'number', 'Em branco = o mesmo do dia útil.')}
          {cfgCampo('limite_he_folga', 'Limite em domingo e feriado (h)', 'number', 'Em branco = sem limite.')}
          {cfgCampo('limite_he_dt', 'Limite em folga trabalhada (h)', 'number', 'Em branco = o mesmo de domingo e feriado.')}
          {cfgCampo('he_pct_normal', 'Hora extra em dia útil e sábado (%)', 'number', 'Padrão 50%. Muda o valor da hora extra nas próximas folhas calculadas.')}
          {cfgCampo('he_pct_folga', 'Hora extra em domingo, feriado e folga trabalhada (%)', 'number', 'Padrão 100%.')}
          {cfgCampo('entrada_padrao', 'Entrada padrão', 'time')}{cfgCampo('saida_padrao', 'Saída padrão', 'time')}{cfgCampo('intervalo_padrao', 'Intervalo padrão (min)')}
          {cfgCampo('noturno_ini', 'Início do horário noturno', 'time', 'Padrão urbano: 22h (CLT, art. 73).')}{cfgCampo('noturno_fim', 'Fim do horário noturno', 'time', 'Padrão urbano: 5h.')}
          {cfgCampo('alim_tolerancia_pct', 'Tolerância da nota de alimentação (%)', 'number', 'Nota vinculada acima do apurado no ponto além desta margem exige justificativa para ser aprovada.')}
          {cfgCampo('noturno_pct', 'Adicional noturno (%)', 'number', 'Mínimo legal de 20%; confira a convenção coletiva.')}
          <label><span>Hora noturna reduzida</span><select data-edita disabled={!eh('diretor', 'dp')} value={dados.cfg?.noturno_hora_reduzida ? 's' : 'n'} aria-label="Hora noturna reduzida"
            onChange={(e) => tentar(() => q(sb.from('ponto_config').update({ noturno_hora_reduzida: e.target.value === 's' }).eq('obra_id', obra.id)), recarregar, 'Configuração salva.')}>
            <option value="s">Sim · hora de 52min30s</option><option value="n">Não · hora de 60 min</option></select><small>Com a hora reduzida, cada hora de relógio no período noturno vale 1,1429 hora.</small></label>
          <label><span>Prorrogação do horário noturno</span><select data-edita disabled={!eh('diretor', 'dp')} value={dados.cfg?.noturno_prorroga || 'integral'} aria-label="Prorrogação do horário noturno"
            onChange={(e) => tentar(() => q(sb.from('ponto_config').update({ noturno_prorroga: e.target.value }).eq('obra_id', obra.id)), recarregar, 'Configuração salva. Vale para os dias gravados a partir de agora.')}>
            <option value="integral">Paga · para quem trabalhou a janela noturna inteira</option><option value="mista">Paga · para qualquer turno com hora noturna que passe do fim da janela</option><option value="nao">Não paga adicional sobre a prorrogação</option></select>
            <small>CLT, art. 73, § 5º e Súmula 60, II, do TST: quem vem do período noturno e continua depois das {String(dados.cfg?.noturno_fim || '05:00').slice(0, 5)} recebe o adicional também nessas horas.</small></label>
          <label><span>Falta sem justificativa desconta o DSR</span><select data-edita disabled={!eh('diretor', 'dp')} value={dados.cfg?.desconta_dsr === false ? 'n' : 's'} aria-label="Desconto de DSR por falta"
            onChange={(e) => tentar(() => q(sb.from('ponto_config').update({ desconta_dsr: e.target.value === 's' }).eq('obra_id', obra.id)), recarregar, 'Configuração salva.')}>
            <option value="s">Sim · perde o domingo e o feriado da semana</option><option value="n">Não · desconta só o dia da falta</option></select><small>Lei 605/49, art. 6º. Só a falta “F” conta; atestado, abono e afastamento não.</small></label>
        </div>
        <h4 style={{ margin: '14px 0 6px' }}>Horário por dia da semana</h4>
        <table style={{ width: 'auto' }}><thead><tr><th>Dia</th><th>Entrada</th><th>Saída</th><th>Intervalo (min)</th></tr></thead>
          <tbody>{['Domingo', 'Segunda', 'Terça', 'Quarta', 'Quinta', 'Sexta', 'Sábado'].map((nome, d) => { const h = dados.cfg?.horario_dias?.[d] || {}
            const grava = (k, v) => tentar(() => q(sb.from('ponto_config').update({ horario_dias: { ...(dados.cfg?.horario_dias || {}), [d]: { ...h, [k]: v } } }).eq('obra_id', obra.id)), recarregar)
            return <tr key={d}><td>{nome}</td>{[['entrada', 'time'], ['saida', 'time'], ['intervalo', 'number']].map(([k, t]) => <td key={k}><input data-edita type={t} disabled={!eh('diretor', 'dp')} defaultValue={h[k] ?? ''} key={d + k + (h[k] ?? '')} aria-label={`${k} de ${nome}`} style={{ width: 110 }}
              onBlur={(e) => String(e.target.value) !== String(h[k] ?? '') && grava(k, e.target.value)} /></td>)}</tr> })}</tbody></table>
        <p className="nota">Em branco, vale o horário padrão acima. O horário do dia é o que vem preenchido ao lançar o ponto; a carga do dia e os limites continuam nos campos de carga e de limite.</p></section>}
      {ficha && <Ficha col={ficha.id ? ficha : null} cad={dados} onClose={async (mudou, id) => { setFicha(null); if (mudou) { recarregar(); if (id && !ficha.id) { const c = await q(sb.from('colaboradores').select('*').eq('id', id).single()); const p = await q(sb.from('colaborador_privado').select('*').eq('colaborador_id', id).maybeSingle()); setFicha({ ...c, priv: p, docs: [] }) } } }} />}
    </>
  )
}

// mão de obra prevista no planejamento × paga na folha fechada, por serviço e tipo (sem valores individuais)
function PrevistoPago({ obra }) {
  const [mes, setMes] = useState(mesAnteriorISO)
  const { dados, erro } = useDados(() => q(sb.rpc('pessoal_previsto_pago', { p_obra: obra.id, p_comp: mes + '-01' })), [obra.id, mes])
  const tot = (k) => (dados || []).reduce((a, x) => a + Number(x[k] || 0), 0)
  return (<section className="bloco"><div className="bloco-topo"><h3>Mão de obra prevista × paga · {obra.codigo}</h3>
    <label className="linha">Folha de <input type="month" value={mes} onChange={(e) => e.target.value && setMes(e.target.value)} aria-label="Mês da folha" /></label></div>
    <p className="nota">Previsto: custo de pessoal de um mês no planejamento aprovado (salários, horas extras e leis sociais). Pago: custo total da folha do mês (bruto mais encargos), pelo serviço e tipo de cada colaborador. Mostra totais por serviço, nunca valores de uma pessoa.</p>
    <Erro msg={erro} />{!dados && !erro && <Carregando />}
    {dados && <div className="rolagem"><table><thead><tr><th>Tipo</th><th>Serviço</th><th className="dir">Pessoas</th><th className="dir">Previsto</th><th className="dir">Pago</th><th className="dir">Diferença</th><th className="dir">Horas extras</th><th className="dir">Valor das extras (com DSR)</th><th className="dir">Acima do limite</th></tr></thead>
      <tbody>{dados.map((x) => <tr key={x.tipo + x.servico}><td>{x.tipo === 'indireto' ? 'Indireta' : 'Direta'}</td><td>{x.servico}</td><td className="dir">{x.pessoas || ''}</td><td className="dir">{brl(x.previsto)}</td><td className="dir">{brl(x.pago)}</td>
        <td className={'dir ' + (x.diferenca > 0.005 ? 'neg' : x.diferenca < -0.005 ? 'pos' : '')}>{brl(x.diferenca)}</td><td className="dir">{Number(x.he_horas) ? Number(x.he_horas).toLocaleString('pt-BR') + ' h' : ''}</td><td className="dir">{Number(x.he_valor) ? brl(x.he_valor) : ''}</td>
        <td className="dir">{Number(x.acima_h) ? <Selo tom="ruim">{Number(x.acima_h).toLocaleString('pt-BR')} h</Selo> : ''}</td></tr>)}
        {!dados.length && <tr><td colSpan="9" className="vazio">Sem planejamento aprovado nem folha calculada para este mês.</td></tr>}
        {dados.length > 1 && <tr className="total"><td colSpan="2">Total</td><td className="dir">{tot('pessoas')}</td><td className="dir">{brl(tot('previsto'))}</td><td className="dir">{brl(tot('pago'))}</td><td className="dir">{brl(tot('diferenca'))}</td><td className="dir">{tot('he_horas').toLocaleString('pt-BR')} h</td><td className="dir">{brl(tot('he_valor'))}</td><td className="dir">{tot('acima_h') ? tot('acima_h').toLocaleString('pt-BR') + ' h' : ''}</td></tr>}</tbody></table></div>}
    <QuadrosPessoal obra={obra} mes={mes} />
  </section>)
}

// quadro por função (previsto × pago), comparativo por colaborador e horas extras previstas × realizadas
function QuadrosPessoal({ obra, mes }) {
  const { eh } = useApp(); const ano = Number(mes.slice(0, 4)); const n2 = (v) => Number(v || 0).toLocaleString('pt-BR', { maximumFractionDigits: 1 })
  const { dados } = useDados(async () => {
    const [fn, col, he] = await Promise.all([eh('diretor', 'dp') ? sb.rpc('pessoal_quadro_funcao', { p_obra: obra.id, p_comp: mes + '-01' }).then((r) => r.data || []) : [],
      sb.rpc('pessoal_colaborador_mes', { p_obra: obra.id, p_comp: mes + '-01' }).then((r) => r.data || []), sb.rpc('he_prevista_real', { p_obra: obra.id, p_ano: ano }).then((r) => r.data || [])])
    return { fn, col, he }
  }, [obra.id, mes])
  if (!dados) return null
  const dif = (a, b) => <td className={'dir ' + (a - b > 0.005 ? 'neg' : a - b < -0.005 ? 'pos' : '')}>{brl(a)}</td>
  const MES = ['Jan', 'Fev', 'Mar', 'Abr', 'Mai', 'Jun', 'Jul', 'Ago', 'Set', 'Out', 'Nov', 'Dez']
  return (<>
    {dados.fn.length > 0 && <><h4 style={{ margin: '16px 0 6px' }}>Quadro de funções: previsto × pago</h4>
      <div className="rolagem"><table><thead><tr><th rowSpan="2">Função</th><th colSpan="2" className="dir">Pessoas</th><th colSpan="2" className="dir">Salário e adicionais</th><th colSpan="2" className="dir">Horas extras</th><th colSpan="2" className="dir">Encargos</th><th colSpan="2" className="dir">Total</th></tr>
        <tr>{Array.from({ length: 5 }, (_, i) => [<th key={'p' + i} className="dir">previsto</th>, <th key={'g' + i} className="dir">pago</th>])}</tr></thead>
        <tbody>{dados.fn.map((x) => <tr key={x.funcao}><td>{x.funcao}</td><td className="dir">{n2(x.prev_pessoas)}</td><td className="dir">{x.pago_pessoas}</td><td className="dir">{brl(x.prev_salario)}</td>{dif(Number(x.pago_salario), Number(x.prev_salario))}
          <td className="dir">{brl(x.prev_he)}</td>{dif(Number(x.pago_he), Number(x.prev_he))}<td className="dir">{brl(x.prev_encargos)}</td>{dif(Number(x.pago_encargos), Number(x.prev_encargos))}<td className="dir">{brl(x.prev_total)}</td>{dif(Number(x.pago_total), Number(x.prev_total))}</tr>)}</tbody></table></div>
      <p className="nota">Só o diretor e o DP veem este quadro. Previsto: linhas de mão de obra do planejamento aprovado em um mês cheio, pela função vinculada à linha ou pelo nome depois de “·” na descrição. Pago: folha do mês, pela função do cadastro. Função com uma só pessoa mostra o valor dela.</p></>}
    {dados.col.length > 0 && <><h4 style={{ margin: '16px 0 6px' }}>Por colaborador no período de ponto: serviço, dias e horas extras</h4>
      <div className="rolagem" style={{ maxHeight: 380 }}><table><thead><tr><th>Chapa</th><th>Colaborador</th><th>Função</th><th>Tipo</th><th>Serviço</th><th className="dir">Dias trabalhados</th><th className="dir">Faltas</th><th className="dir">HE 50%</th><th className="dir">HE 100%</th><th className="dir">Acima do limite</th></tr></thead>
        <tbody>{dados.col.map((x) => <tr key={x.colaborador_id}><td>{x.chapa}</td><td>{x.nome}</td><td>{x.funcao || '—'}</td><td>{x.tipo === 'indireto' ? 'Indireta' : 'Direta'}</td><td>{x.servicos}</td><td className="dir">{x.dias}</td><td className="dir">{x.faltas || ''}</td>
          <td className="dir">{Number(x.he50) ? n2(x.he50) : ''}</td><td className="dir">{Number(x.he100) ? n2(x.he100) : ''}</td><td className="dir">{Number(x.acima) ? <Selo tom="ruim">{n2(x.acima)} h</Selo> : ''}</td></tr>)}</tbody></table></div></>}
    {dados.he.length > 0 && <><h4 style={{ margin: '16px 0 6px' }}>Horas extras previstas no plano × realizadas em {ano}</h4>
      <table style={{ width: 'auto' }}><thead><tr><th>Mês</th><th className="dir">Previstas</th><th className="dir">Realizadas</th><th className="dir">Diferença</th><th className="dir">Acima do limite</th></tr></thead>
        <tbody>{dados.he.map((x) => { const d = Number(x.realizadas) - Number(x.previstas); return <tr key={x.mes}><td>{MES[x.mes - 1]}</td><td className="dir">{n2(x.previstas)} h</td><td className="dir">{n2(x.realizadas)} h</td>
          <td className={'dir ' + (d > 0.05 ? 'neg' : d < -0.05 ? 'pos' : '')}>{Number(x.previstas) ? n2(d) + ' h' : '—'}</td><td className="dir">{Number(x.acima) ? <Selo tom="ruim">{n2(x.acima)} h</Selo> : ''}</td></tr> })}</tbody></table>
      <p className="nota">Previstas: “horas extras previstas por pessoa por dia” das linhas de mão de obra do planejamento aprovado × dias trabalhados do mês no plano. Sem esse campo preenchido, a previsão fica zerada.</p></>}
  </>)
}
