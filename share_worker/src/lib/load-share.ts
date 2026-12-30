import { createServerFn } from "@tanstack/react-start";
import { getRequest } from "@tanstack/react-start/server";
import { loadShareResult } from "@/lib/share.server";

export const loadShare = createServerFn({ method: "GET" })
  .validator((id: string) => id)
  .handler(({ data: id }) => loadShareResult(getRequest(), id));
