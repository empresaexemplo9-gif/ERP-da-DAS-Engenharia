import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const key = import.meta.env.VITE_SUPABASE_KEY
const devJwt = import.meta.env.VITE_DEV_JWT // só em teste local, nunca em produção

export const configurado = Boolean(url && key)
export const modoTeste = Boolean(devJwt)
export const sb = configurado
  ? createClient(url, key, devJwt ? { accessToken: async () => devJwt } : {})
  : null

// lança erro legível em português
export async function q(promise) {
  const { data, error } = await promise
  if (error) throw new Error(error.message || String(error))
  return data
}
