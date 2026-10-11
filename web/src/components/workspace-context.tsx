"use client";
import { createContext, useContext, useEffect, useState } from "react";
import { useInfiniteQuery, useQuery } from "@tanstack/react-query";
import type { Api, Row } from "@/lib/api";
import { arrayData } from "@/lib/api";
import type { Locale } from "@/lib/i18n";
export type Workspace = {
  locale: Locale;
  t: (key: string) => string;
  api: Api;
  company: Row;
  user: Row;
  csrf: string;
  can: (permission: string) => boolean;
  reload: () => void;
};
export const WorkspaceContext = createContext<Workspace | null>(null);
export function useWorkspace() {
  const context = useContext(WorkspaceContext);
  if (!context) throw new Error("Workspace required");
  return context;
}
export function useResource(path: string, enabled = true) {
  const { api, company } = useWorkspace();
  return useQuery({
    queryKey: [company.id, path],
    queryFn: async ({ signal }) => (await api(path, { signal })).data,
    enabled,
    staleTime: 15000,
  });
}
export function usePaged(path: string, enabled = true) {
  const { api, company } = useWorkspace();
  const query = useInfiniteQuery({
    queryKey: [company.id, "pages", path],
    initialPageParam: "",
    queryFn: ({ pageParam, signal }) =>
      api(
        path +
          (path.includes("?") ? "&" : "?") +
          "limit=50" +
          (pageParam ? "&after=" + pageParam : ""),
        { signal },
      ),
    getNextPageParam: (page) => page.meta?.next_cursor ?? undefined,
    enabled,
    staleTime: 10000,
  });
  return {
    ...query,
    rows: query.data?.pages.flatMap((p) => arrayData(p.data)) ?? [],
  };
}
// Lookup selects load every page; never silently truncate companies, branches or products.
export function useOptions(path: string, enabled = true) {
  const { api, company } = useWorkspace();
  return useQuery({
    queryKey: [company.id, "options", path],
    queryFn: async ({ signal }) => {
      let cursor: string | undefined;
      const rows: Row[] = [];
      do {
        const page = await api(
          path +
            (path.includes("?") ? "&" : "?") +
            "limit=100" +
            (cursor ? "&after=" + cursor : ""),
          { signal },
        );
        rows.push(...arrayData(page.data));
        cursor = page.meta?.next_cursor ?? undefined;
      } while (cursor);
      return rows;
    },
    enabled,
    staleTime: 10000,
  });
}
export function useDebounced(value: string, ms = 300) {
  const [debounced, setDebounced] = useState(value);
  useEffect(() => {
    const timer = setTimeout(() => setDebounced(value), ms);
    return () => clearTimeout(timer);
  }, [value, ms]);
  return debounced;
}
