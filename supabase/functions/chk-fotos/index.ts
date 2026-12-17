// Fotos do checklist para o dono do equipamento, pela página pública de validação.
// Não exige login: quem chama precisa do token do checklist (o mesmo do link enviado ao dono).
// Devolve links temporários (10 minutos) para as fotos; nada é gravado.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (corpo: unknown, status = 200) =>
  new Response(JSON.stringify(corpo), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ erro: "Método não permitido." }, 405);
  let token = "";
  try { token = String((await req.json())?.token ?? ""); } catch { /* corpo inválido */ }
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(token)) return json({ erro: "Link inválido." }, 400);

  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
  const { data: chk, error } = await sb.from("chk").select("id").eq("token", token).eq("status", "finalizado").in("tipo", ["entrada", "saida"]).maybeSingle();
  if (error) return json({ erro: "Não foi possível consultar o checklist." }, 500);
  if (!chk) return json({ erro: "Link inválido." }, 404);

  const { data: fotos, error: e2 } = await sb.from("chk_fotos").select("tipo, path").eq("chk_id", chk.id).limit(60);
  if (e2) return json({ erro: "Não foi possível listar as fotos." }, 500);
  const saida: { tipo: string; url: string }[] = [];
  for (const f of fotos ?? []) {
    const { data } = await sb.storage.from("equip").createSignedUrl(f.path, 600);
    if (data?.signedUrl) saida.push({ tipo: f.tipo, url: data.signedUrl });
  }
  return json({ fotos: saida });
});
