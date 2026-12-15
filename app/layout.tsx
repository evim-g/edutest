import "./globals.css";
export const metadata = { 
  title: "EduTest",
  description: "Erkin Vohidov ijod maktabi tomonidan yaratilgan test platformasi",
  icons: {
    icon: "/brand/evim-logo.svg",
  } 
};
export default function Root({ children }: { children: React.ReactNode }) {
  return <html lang="uz"><body>{children}</body></html>;
}
