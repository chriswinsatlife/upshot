export interface Failure {
  ok: false;
  error: string;
}

export type Result<T> = { ok: true; data: T } | Failure;

export async function send<T>(
  url: string,
  method: "GET" | "POST" | "PATCH" | "DELETE",
  body?: FormData | object,
): Promise<Result<T>> {
  try {
    const isForm = body instanceof FormData;
    const response = await fetch(url, {
      method,
      headers:
        body && !isForm ? { "content-type": "application/json" } : undefined,
      body: isForm ? body : body && JSON.stringify(body),
    });
    if (response.ok) return { ok: true, data: await response.json<T>() };
    const { error } = await response.json<{ error?: string }>();
    return { ok: false, error: error ?? "Something went wrong" };
  } catch {
    return { ok: false, error: "The connection failed" };
  }
}
