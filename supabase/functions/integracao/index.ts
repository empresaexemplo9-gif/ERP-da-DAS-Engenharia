// Porta de entrada das integrações: sistemas de abastecimento (bomba, comboio, controle de frota) e de balança
// entregam aqui os registros. Quem chama se identifica pela chave da integração, criada na tela "Integrações".
// A função só repassa o pedido ao banco: validação, limite diário, registro repetido e caixa de entrada ficam lá.
const URL_BANCO = Deno.env.get('SUPABASE_URL')!
const CHAVE_PUBLICA = Deno.env.get('SUPABASE_ANON_KEY')!
const CAB = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Headers': 'content-type, x-chave, authorization', 'Access-Control-Allow-Methods': 'POST, GET, OPTIONS' }
const json = (corpo: unknown, status = 200) => new Response(JSON.stringify(corpo), { status, headers: { ...CAB, 'Content-Type': 'application/json; charset=utf-8' } })

const GUIA = {
  uso: 'POST com JSON {"tipo": "abastecimento" | "pesagem", "itens": [ ... ]} e a chave no cabeçalho x-chave (ou Authorization: Bearer). Até 500 registros por chamada. Reenviar o mesmo registro não duplica.',
  abastecimento: { obrigatorios: ['data (AAAA-MM-DD ou DD/MM/AAAA)', 'equipamento (código, prefixo ou placa)', 'litros'], opcionais: ['id', 'hora', 'medidor (horímetro ou odômetro)', 'encerrante_ini', 'encerrante_fim', 'tanque', 'responsavel', 'produto'] },
  pesagem: { obrigatorios: ['data', 'ticket', 'liquido (ou bruto e tara)'], opcionais: ['hora', 'placa', 'unidade (kg ou t)', 'material', 'fornecedor', 'cnpj', 'motorista', 'transportador', 'sentido (entrada ou saida)'] },
  resposta: '{"recebidos": n, "repetidos": n, "lancados_sozinhos": n, "recusados": [{"linha": n, "motivo": "..."}]}',
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CAB })
  if (req.method === 'GET') return json(GUIA)
  if (req.method !== 'POST') return json({ erro: 'Use POST.' }, 405)
  const chave = (req.headers.get('x-chave') || (req.headers.get('authorization') || '').replace(/^Bearer\s+/i, '')).trim()
  if (!chave.startsWith('ear_')) return json({ erro: 'Informe a chave da integração no cabeçalho x-chave.' }, 401)
  const texto = await req.text()
  if (texto.length > 1_500_000) return json({ erro: 'Envio grande demais. Mande até 500 registros por chamada.' }, 413)
  let corpo: { tipo?: string; itens?: unknown; origem?: string }
  try { corpo = JSON.parse(texto) } catch { return json({ erro: 'O corpo do pedido não é um JSON válido.' }, 400) }
  if (!corpo || typeof corpo !== 'object' || Array.isArray(corpo)) return json({ erro: 'Envie um objeto com "tipo" e "itens".', guia: GUIA.uso }, 400)

  const r = await fetch(`${URL_BANCO}/rest/v1/rpc/integracao_receber`, { method: 'POST',
    headers: { apikey: CHAVE_PUBLICA, Authorization: `Bearer ${CHAVE_PUBLICA}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ p_chave: chave, p_tipo: String(corpo.tipo || ''), p_itens: corpo.itens ?? null, p_origem: null }) })
  const resp = await r.json().catch(() => null)
  if (r.ok) return json(resp)
  const msg = resp?.message || 'Não foi possível receber os registros.'
  return json({ erro: msg }, resp?.code === '28000' ? 401 : /Limite de/.test(msg) ? 429 : 400)
})
