-- Funções de trigger não precisam ser chamáveis pela API; search_path fixo em em_rpc.
alter function em_rpc() set search_path = public;
revoke execute on function fn_audit(), fn_bloqueia_fechado(), fn_compra_guard(), fn_compra_filho_guard(), fn_medicao_guard(),
  fn_novo_usuario(), fn_plan_guard(), fn_plan_filho_guard(), fn_projecao_guard() from authenticated, public, anon;
