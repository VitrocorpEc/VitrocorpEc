/*
 * VitroCorp Academy — public runtime configuration.
 * Safe defaults: disconnected, no remote database, no writes.
 * A deployment may opt into the isolated Pilot by setting the exact project
 * URL/ref and its publishable key. Never put service_role or secret keys here.
 */
window.VITROCORP_ACADEMY_RUNTIME_CONFIG = Object.freeze({
  target: 'disconnected',
  projectRef: '',
  supabaseUrl: '',
  publishableKey: '',
  allowWrites: false
});
