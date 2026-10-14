"use client";
import { useState } from "react";
import { request } from "@/lib/api";
import { type Locale } from "@/lib/i18n";
import { Button, ErrorNotice } from "./ui";

export function Recovery({
  locale,
  purpose,
  back,
}: {
  locale: Locale;
  purpose: "VERIFY" | "RESET";
  back: () => void;
}) {
  const tr = (uz: string, ru: string) => (locale === "uz" ? uz : ru);
  const [identifier, setIdentifier] = useState("");
  const [sent, setSent] = useState(false),
    [done, setDone] = useState(false),
    [busy, setBusy] = useState(false);
  const [error, setError] = useState<unknown>();
  async function submit(form?: FormData) {
    if (busy) return;
    setBusy(true);
    setError(undefined);
    try {
      const confirming = sent && !!form;
      await request(
        "/api/auth/recovery/" +
          (confirming
            ? purpose === "VERIFY"
              ? "verify"
              : "reset"
            : "request"),
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            identifier: identifier.trim(),
            ...(confirming ? { code: form.get("code") } : { purpose }),
            ...(confirming && purpose === "RESET"
              ? {
                  password: form.get("password"),
                  password_confirmation: form.get("confirmation"),
                }
              : {}),
          }),
        },
      );
      if (confirming) setDone(true);
      else setSent(true);
    } catch (e) {
      setError(e);
    } finally {
      setBusy(false);
    }
  }
  return (
    <>
      <h2>
        {purpose === "VERIFY"
          ? tr("Hisobni tasdiqlash", "Подтверждение аккаунта")
          : tr("Parolni tiklash", "Восстановление пароля")}
      </h2>
      {done ? (
        <div className="notice success">
          {tr(
            "Bajarildi. Endi hisobingizga kiring.",
            "Готово. Теперь войдите в аккаунт.",
          )}
        </div>
      ) : (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            void submit(new FormData(e.currentTarget));
          }}
        >
          {!sent ? (
            <label className="field">
              <span>{tr("Email yoki telefon", "Email или телефон")}</span>
              <input
                required
                maxLength={254}
                autoComplete="username"
                value={identifier}
                onChange={(e) => setIdentifier(e.target.value)}
              />
            </label>
          ) : (
            <>
              <p>
                {tr(
                  "Agar hisob va mos aloqa kanali mavjud bo‘lsa, kod yuboriladi. Kod 10 daqiqa amal qiladi.",
                  "Если аккаунт и подходящий канал связи существуют, код будет отправлен. Он действует 10 минут.",
                )}
              </p>
              <p>{identifier}</p>
              <label className="field">
                <span>{tr("8 xonali kod", "Код из 8 цифр")}</span>
                <input
                  name="code"
                  required
                  pattern="[0-9]{8}"
                  minLength={8}
                  maxLength={8}
                  inputMode="numeric"
                  autoComplete="one-time-code"
                />
              </label>
              {purpose === "RESET" && (
                <>
                  <label className="field">
                    <span>{tr("Yangi parol", "Новый пароль")}</span>
                    <input
                      name="password"
                      type="password"
                      autoComplete="new-password"
                      required
                      minLength={12}
                      maxLength={128}
                    />
                  </label>
                  <label className="field">
                    <span>
                      {tr("Yangi parolni takrorlang", "Повторите новый пароль")}
                    </span>
                    <input
                      name="confirmation"
                      type="password"
                      autoComplete="new-password"
                      required
                      minLength={12}
                      maxLength={128}
                    />
                  </label>
                  <p>
                    {tr(
                      "Kamida 12 belgi. Barcha eski sessiyalar bekor qilinadi.",
                      "Не менее 12 символов. Все прежние сеансы будут завершены.",
                    )}
                  </p>
                </>
              )}
            </>
          )}
          {!!error && <ErrorNotice error={error} locale={locale} />}
          <Button type="submit" disabled={busy}>
            {sent
              ? tr("Tasdiqlash", "Подтвердить")
              : tr("Kod yuborish", "Отправить код")}
          </Button>
          {sent && (
            <>
              <button
                type="button"
                className="text-button"
                disabled={busy}
                onClick={() => void submit()}
              >
                {tr("Kodni qayta yuborish", "Отправить код повторно")}
              </button>
              <button
                type="button"
                className="text-button"
                disabled={busy}
                onClick={() => {
                  setSent(false);
                  setError(undefined);
                }}
              >
                {tr("Manzilni o‘zgartirish", "Изменить адрес")}
              </button>
            </>
          )}
        </form>
      )}
      <button
        className="text-button auth-switch"
        disabled={busy}
        onClick={back}
      >
        {tr("Kirishga qaytish", "Вернуться ко входу")}
      </button>
    </>
  );
}
