import { describe, expect, it } from "vitest";
import { NextRequest } from "next/server";
import { middleware } from "../middleware";

/**
 * `www.stui.net` and `stui.net` are both bound to this worker as
 * custom domains, so without a canonical-host redirect the whole site is
 * reachable — and indexable — twice.
 */
function request(url: string, host: string, headers: Record<string, string> = {}, method = "GET") {
  return new NextRequest(new URL(url), {
    method,
    headers: new Headers({ host, ...headers }),
  });
}

describe("canonical host", () => {
  it("permanently redirects www to the apex, preserving path and query", () => {
    const res = middleware(
      request("https://www.stui.net/en/docs/hooks?x=1", "www.stui.net"),
    );
    expect(res.status).toBe(308);
    expect(res.headers.get("location")).toBe("https://stui.net/en/docs/hooks?x=1");
  });

  it("redirects assets and API routes too, so a moved document stops pulling from www", () => {
    for (const path of ["/_next/static/chunk.js", "/api/curated", "/opengraph-image"]) {
      const res = middleware(request(`https://www.stui.net${path}`, "www.stui.net"));
      expect(res.status, path).toBe(308);
      expect(res.headers.get("location"), path).toBe(`https://stui.net${path}`);
    }
  });

  it("keeps an admin form POST a POST across the host move", () => {
    // A 301 lets clients replay a POST as a body-less GET (#6561 W01-07).
    for (const path of ["/api/admin/login", "/api/admin/post"]) {
      const res = middleware(request(`https://www.stui.net${path}`, "www.stui.net", {}, "POST"));
      expect(res.status, path).toBe(308);
      expect(res.headers.get("location"), path).toBe(`https://stui.net${path}`);
    }
  });

  it("leaves the apex host alone", () => {
    const res = middleware(request("https://stui.net/en", "stui.net"));
    expect(res.status).not.toBe(308);
  });

  it("leaves localhost and preview hosts alone", () => {
    for (const host of ["localhost:3000", "stui-web.pages.dev"]) {
      const res = middleware(request("https://example.test/en", host));
      expect(res.status, host).not.toBe(308);
    }
  });

  it("still applies security headers to the redirect", () => {
    const res = middleware(request("https://www.stui.net/en", "www.stui.net"));
    expect(res.headers.get("X-Content-Type-Options")).toBe("nosniff");
    expect(res.headers.get("Strict-Transport-Security")).toContain("max-age=");
  });
});

describe("dotted well-known paths", () => {
  it("does not locale-prefix /llms.txt", () => {
    const res = middleware(request("https://stui.net/llms.txt", "stui.net"));
    expect(res.status).not.toBe(307);
    expect(res.status).not.toBe(308);
    expect(res.headers.get("location")).toBeNull();
  });
});

describe("public auth aliases (#5767)", () => {
  it("does not locale-prefix /auth/callback into a 404", () => {
    const res = middleware(
      request("https://stui.net/auth/callback?code=abc&state=1", "stui.net"),
    );
    expect(res.status).toBe(307);
    expect(res.headers.get("location")).toBe(
      "https://app.stui.net/auth/callback?code=abc&state=1",
    );
  });

  it("hops an already-localized callback to the CWC app", () => {
    const res = middleware(
      request("https://stui.net/en/auth/callback?code=abc", "stui.net"),
    );
    expect(res.status).toBe(307);
    expect(res.headers.get("location")).toBe(
      "https://app.stui.net/auth/callback?code=abc",
    );
  });

  it("folds /login onto /signin before locale prefixing", () => {
    const res = middleware(request("https://stui.net/login", "stui.net"));
    expect(res.status).toBe(308);
    expect(res.headers.get("location")).toBe("https://stui.net/signin");
  });

  it("folds a localized /register onto /signin", () => {
    const res = middleware(request("https://stui.net/zh/register", "stui.net"));
    expect(res.status).toBe(308);
    expect(res.headers.get("location")).toBe("https://stui.net/zh/signin");
  });

  it("locale-prefixes /signin and the /signup redirect", () => {
    const signin = middleware(
      request("https://stui.net/signin", "stui.net", {
        "accept-language": "ja,en;q=0.8",
      }),
    );
    expect(signin.status).toBe(307);
    expect(signin.headers.get("location")).toBe("https://stui.net/ja/signin");

    const signup = middleware(request("https://stui.net/signup", "stui.net"));
    expect(signup.status).toBe(307);
    expect(signup.headers.get("location")).toBe("https://stui.net/en/signup");
  });

  it("leaves an already-localized sign-in page unprefixed", () => {
    const res = middleware(request("https://stui.net/en/signin", "stui.net"));
    expect(res.status).not.toBe(307);
    expect(res.headers.get("location")).toBeNull();
  });
});

describe("locale prefix", () => {
  it("prefixes a bare path with the detected locale", () => {
    const res = middleware(
      request("https://stui.net/install", "stui.net", {
        "accept-language": "ja,en;q=0.8",
      }),
    );
    expect(res.status).toBe(307);
    expect(res.headers.get("location")).toBe("https://stui.net/ja/install");
  });

  it("leaves an already-localized path, including pt-BR, unprefixed", () => {
    for (const path of ["/zh/install", "/pt-BR/docs/guide", "/de"]) {
      const res = middleware(request(`https://stui.net${path}`, "stui.net"));
      expect(res.status, path).not.toBe(307);
      expect(res.headers.get("location"), path).toBeNull();
    }
  });

  it("folds a miscased locale prefix onto its canonical spelling", () => {
    // Without this the segment reads as bare and the request lands on
    // `/en/pt-br/install`, which is a 404 rather than the Portuguese page.
    const res = middleware(
      request("https://stui.net/pt-br/install?x=1", "stui.net"),
    );
    expect(res.status).toBe(308);
    expect(res.headers.get("location")).toBe("https://stui.net/pt-BR/install?x=1");
  });

  it("settles after one canonicalizing redirect", () => {
    const res = middleware(request("https://stui.net/pt-BR/install", "stui.net"));
    expect(res.status).not.toBe(308);
    expect(res.headers.get("location")).toBeNull();
  });

  it("folds /zh-CN and /zh-Hans locale path aliases onto /zh with 308", () => {
    for (const [path, want] of [
      ["/zh-CN", "/zh"],
      ["/zh-cn", "/zh"],
      ["/zh-Hans", "/zh"],
      ["/zh-hans", "/zh"],
      ["/zh-CN/install?x=1", "/zh/install?x=1"],
      ["/ZH-HANS/docs/guide", "/zh/docs/guide"],
    ]) {
      const res = middleware(request(`https://stui.net${path}`, "stui.net"));
      expect(res.status, path).toBe(308);
      expect(res.headers.get("location"), path).toBe(`https://stui.net${want}`);
    }
    const proto = middleware(request("https://stui.net/constructor", "stui.net"));
    expect(proto.status).toBe(307);
    expect(proto.headers.get("location")).toBe("https://stui.net/en/constructor");
  });
});

describe("install aliases (M2, UX-13)", () => {
  it("sends bare /download and /desktop to the app page and /pricing to install, in one hop", () => {
    const res = middleware(request("https://stui.net/desktop?ref=x", "stui.net", { "accept-language": "ja,en;q=0.8" }));
    expect(res.status).toBe(307);
    expect(res.headers.get("location")).toBe("https://stui.net/ja/app?ref=x");
    for (const [path, want] of [["/download", "/ja/app"], ["/pricing", "/ja/install"]]) {
      const res = middleware(
        request(`https://stui.net${path}?ref=x`, "stui.net", {
          "accept-language": "ja,en;q=0.8",
        }),
      );
      expect(res.status, path).toBe(307);
      expect(res.headers.get("location"), path).toBe(`https://stui.net${want}?ref=x`);
    }
  });

  it("keeps an existing locale, folding miscased prefixes in the same hop", () => {
    for (const [path, want] of [
      ["/zh/download", "/zh/app"],
      ["/en/pricing", "/en/install"],
      ["/pt-br/desktop", "/pt-BR/app"],
      ["/zh-cn/pricing", "/zh/install"],
    ]) {
      const res = middleware(request(`https://stui.net${path}`, "stui.net"));
      expect(res.status, path).toBe(307);
      expect(res.headers.get("location"), path).toBe(`https://stui.net${want}`);
    }
  });

  it("permanently redirects /security and /trust aliases to /docs/trust", () => {
    for (const [path, want] of [
      ["/security", "/en/docs/trust"],
      ["/trust", "/en/docs/trust"],
      ["/zh/security", "/zh/docs/trust"],
      ["/zh-CN/trust", "/zh/docs/trust"],
    ]) {
      const res = middleware(request(`https://stui.net${path}`, "stui.net"));
      expect(res.status, path).toBe(308);
      expect(res.headers.get("location"), path).toBe(`https://stui.net${want}`);
    }
  });

  it("leaves deeper paths that merely start with an alias alone", () => {
    const res = middleware(request("https://stui.net/en/docs/pricing", "stui.net"));
    expect(res.headers.get("location")).toBeNull();
  });
});
