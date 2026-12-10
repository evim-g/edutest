import { createClient } from "@supabase/supabase-js";

export const supabase = createClient(
  process.env.NEXT_PUBLIC_SUPABASE_URL!,
  process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!
);

// "@" bo'lsa o'qituvchi emaili, aks holda login -> virtual email
const toEmail = (id: string) => {
  const v = id.trim().toLowerCase();
  return v.includes("@") ? v : `${v}@edutest.uz`;
};

export type SignUp = {
  role: "teacher" | "student";
  first_name: string;
  last_name: string;
  school?: string;
  subject?: string;
  grade?: number;
  letter?: string;
};

export const signUp = (id: string, password: string, data: SignUp) =>
  supabase.auth.signUp({ email: toEmail(id), password, options: { data } });

export const signIn = (id: string, password: string) =>
  supabase.auth.signInWithPassword({ email: toEmail(id), password });
