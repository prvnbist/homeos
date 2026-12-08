import { describe, expect, it } from "vite-plus/test";
import { readSupabaseConfig } from "./config";

describe("Supabase config", () => {
  it("reads the URL and anon key, and builds the login endpoint", () => {
    const config = readSupabaseConfig({
      VITE_SUPABASE_URL: "https://ref.supabase.co/",
      VITE_SUPABASE_ANON_KEY: "anon",
    });
    expect(config).toEqual({
      url: "https://ref.supabase.co",
      anonKey: "anon",
      loginEndpoint: "https://ref.supabase.co/functions/v1/login",
    });
  });

  it("names what is missing or wrong, without echoing the key", () => {
    expect(() => readSupabaseConfig({ VITE_SUPABASE_ANON_KEY: "anon" })).toThrow(
      /VITE_SUPABASE_URL/,
    );
    expect(() => readSupabaseConfig({ VITE_SUPABASE_URL: "https://ref.supabase.co" })).toThrow(
      /VITE_SUPABASE_ANON_KEY/,
    );
    expect(() =>
      readSupabaseConfig({
        VITE_SUPABASE_URL: "http://ref.supabase.co",
        VITE_SUPABASE_ANON_KEY: "secret-ish",
      }),
    ).toThrow(/https/);
    try {
      readSupabaseConfig({ VITE_SUPABASE_URL: "nope", VITE_SUPABASE_ANON_KEY: "secret-ish" });
    } catch (error) {
      expect(String(error)).not.toContain("secret-ish");
    }
  });
});
