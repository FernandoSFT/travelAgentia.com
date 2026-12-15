export const januaryProgramme = '/programa-implementacion-ia-agencias-viajes-enero-2027/';

export const redirects: Record<string, string> = {
  '/servicios/consultoria': '/consultoria',
  '/servicios/formacion': '/formacion',
  '/cursos': '/formacion',
  '/servicios/llaves-en-mano': '/servicios',
  '/servicios/ponencias': '/prensa-y-ponente',
  '/curso-chatgpt-work-agencias-viajes': januaryProgramme,
};

const noIndexPaths = new Set([
  '/404', '/404.html', '/aviso-legal', '/cookies', '/gracias',
  '/privacidad', '/reserva-cita', '/reservar',
]);

export function isIndexable(pathname: string): boolean {
  const path = pathname.replace(/\/$/, '');
  return !noIndexPaths.has(path) && !Object.hasOwn(redirects, path);
}
