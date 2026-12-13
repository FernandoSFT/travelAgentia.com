export const unavailableLeadMessage =
  'El formulario no está disponible temporalmente. Escríbenos a automatiza2@automatiza2.com.';

export function getLeadWebhook(value?: string): string | undefined {
  const endpoint = value?.trim();
  if (!endpoint || !/^(?:https:\/\/|\/(?![/\\]))/i.test(endpoint)) return undefined;

  try {
    const url = new URL(endpoint, 'https://travelagentia.com');
    if (url.protocol === 'https:' && !url.username && !url.password && url.pathname !== '/' && !url.hash) {
      return endpoint;
    }
  } catch {
    return undefined;
  }
}

export function isLeadAccepted(response: Response): boolean {
  const contentType = response.headers.get('content-type')?.toLowerCase();
  return response.ok && !contentType?.includes('text/html');
}
