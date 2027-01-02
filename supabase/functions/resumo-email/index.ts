// Envia por e-mail o resumo diário de produção já validado aos destinatários ativos da obra.
// Sai pela caixa da empresa na Microsoft 365, quando a parte do servidor do vínculo está configurada (ver ../_shared/microsoft.ts);
// senão, pelo serviço de envio (segredos RESEND_API_KEY e EMAIL_REMETENTE na função).
// Sem eles, responde "não configurado" e a tela continua com o envio pelo programa de e-mail do usuário.
import { createClient } from 'npm:@supabase/supabase-js@2'
import { transporteDeEmail, anotarEnvio } from '../_shared/microsoft.ts'

const cors = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type', 'Access-Control-Allow-Methods': 'POST, OPTIONS' }
const json = (corpo: unknown, status = 200) => new Response(JSON.stringify(corpo), { status, headers: { ...cors, 'Content-Type': 'application/json' } })
const esc = (s: unknown) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c] as string))
const num = (v: unknown, casas = 2) => (v == null || v === '' ? '—' : Number(v).toLocaleString('pt-BR', { maximumFractionDigits: casas }))
const COND: Record<string, string> = { trabalhado: 'Trabalhado', parcial: 'Parcial', impraticavel: 'Impraticável', folga: 'Folga' }
const CLIMA: Record<string, string> = { sol: 'Sol', nublado: 'Nublado', chuva: 'Chuva' }
const td = 'padding:6px 10px;border-bottom:1px solid #e5e5e5;'

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (req.method !== 'POST') return json({ erro: 'Método não permitido.' }, 405)
  // tudo com as permissões de quem chamou: só quem enxerga o resumo e os destinatários consegue mandar
  const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, { global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } }, auth: { persistSession: false } })
  const envio = await transporteDeEmail(sb)
  if (!envio) return json({ erro: 'nao_configurado' }, 200)
  let obra = '', data = ''
  try { const b = await req.json(); obra = String(b?.obra_id ?? ''); data = String(b?.data ?? '') } catch { return json({ erro: 'Pedido inválido.' }, 400) }
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(obra) || !/^\d{4}-\d{2}-\d{2}$/.test(data)) return json({ erro: 'Pedido inválido.' }, 400)
  const { data: r, error } = await sb.from('resumo_diario').select('status, obs, dados, validado_por').eq('obra_id', obra).eq('data', data).maybeSingle()
  if (error || !r || !['validado', 'enviado'].includes(r.status) || !r.dados) return json({ erro: 'O resumo precisa estar validado antes do envio.' }, 400)
  const { data: dest } = await sb.from('resumo_destinatarios').select('email').eq('obra_id', obra).eq('ativo', true)
  const para = [...new Set((dest ?? []).map((d) => String(d.email).trim().toLowerCase()).filter((e) => /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e)))]
  if (!para.length) return json({ erro: 'Cadastre ao menos um destinatário ativo do resumo diário.' }, 400)
  // registra o envio antes de mandar: a função do banco confere o perfil de quem chamou
  const { error: e2 } = await sb.rpc('resumo_diario_marcar_envio', { p_obra: obra, p_data: data, p_para: para.join(', ') })
  if (e2) return json({ erro: e2.message }, 403)
  const d = r.dados as Record<string, any>, di = d.diario ?? {}, eq = d.equipamentos ?? {}
  const dia = data.split('-').reverse().join('/')
  const servs = (d.servicos ?? []).map((s: any) => `<tr><td style="${td}">${esc(s.servico)}${s.nome ? ' · ' + esc(s.nome) : ''}</td><td style="${td}">${esc(s.trecho ?? s.frentes ?? '—')}</td><td style="${td}text-align:right">${num(s.planejado)}</td><td style="${td}text-align:right">${num(s.executado)} ${esc(s.unidade)}</td><td style="${td}text-align:right">${s.eficiencia == null ? '—' : num(s.eficiencia, 0) + '%'}</td><td style="${td}text-align:right">${num(s.acumulado)}</td></tr>`).join('')
  const ocs = (d.ocorrencias ?? []).map((o: any) => `<li>${esc(o.codigo)} · ${esc(o.descricao)}: ${num(o.horas, 1)} h de ${esc(o.tipo)} · ${esc(o.texto)}</li>`).join('')
  const html = `<div style="font-family:Arial,Helvetica,sans-serif;font-size:14px;color:#111">
<h2 style="margin:0 0 4px">Resumo diário de produção · ${esc(dia)}</h2>
<p style="margin:0 0 12px;color:#555">${esc(d.obra?.codigo)} · ${esc(d.obra?.nome)}${d.obra?.trecho ? ' · ' + esc(d.obra.trecho) : ''}</p>
<p><b>Condição:</b> ${esc(COND[di.condicao] ?? '—')} · <b>Clima:</b> ${esc(CLIMA[di.clima] ?? '—')}${di.chuva_mm != null ? ' · chuva de ' + num(di.chuva_mm, 1) + ' mm' : ''} · <b>Efetivo:</b> ${num(di.efetivo ?? d.efetivo_ponto, 0)}${di.motivo_parada ? '<br><b>Motivo de parada:</b> ' + esc(di.motivo_parada) : ''}</p>
${servs ? `<table style="border-collapse:collapse;width:100%;max-width:820px"><thead><tr style="background:#111;color:#fff"><th style="${td}text-align:left">Serviço</th><th style="${td}text-align:left">Trecho</th><th style="${td}text-align:right">Planejado</th><th style="${td}text-align:right">Realizado</th><th style="${td}text-align:right">Eficiência</th><th style="${td}text-align:right">Acumulado</th></tr></thead><tbody>${servs}</tbody></table>` : '<p><b>Dia sem produção lançada.</b></p>'}
<p><b>Equipamentos:</b> ${num(eq.horas_trab, 1)} h trabalhadas · ${num(eq.parada_mecanica, 1)} h de parada mecânica · ${num(eq.litros, 0)} L de combustível</p>
${ocs ? `<p style="margin-bottom:4px"><b>Ocorrências mecânicas e paradas</b></p><ul style="margin-top:0">${ocs}</ul>` : ''}
${r.obs ? `<p><b>Observações do controller:</b> ${esc(r.obs)}</p>` : ''}
<p style="color:#777;font-size:12px">Validado por ${esc(r.validado_por ?? '')}. Enviado pelo EAR · DAS Engenharia.</p></div>`
  if (!(await envio.enviar(para, `Resumo diário de produção · ${d.obra?.codigo ?? ''} · ${dia}`, html))) return json({ erro: 'O serviço de e-mail recusou o envio.' }, 502)
  await anotarEnvio(sb, envio, { obra_id: obra, tela: 'Resumo diário', destino: para.join(', ') })
  return json({ enviado: para })
})
