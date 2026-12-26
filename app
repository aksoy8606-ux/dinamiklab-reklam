from datetime import datetime
import uuid
import gspread
import pandas as pd
import streamlit as st
from google.oauth2.service_account import Credentials

st.set_page_config(page_title="Dinamiklab Teklif Asistanı", layout="wide")

SCOPES = [
    "https://www.googleapis.com/auth/spreadsheets",
    "https://www.googleapis.com/auth/drive",
]

TEKLIF_HEADERS = [
    "Teklif No",
    "Tarih",
    "Hazirlayan",
    "Firma",
    "Yetkili",
    "Telefon",
    "Eposta",
    "Adres",
    "Ürün kodu",
    "Ürün ismi",
    "Özellik",
    "Adet",
    "Birim Fiyat",
    "Toplam f.",
    "Para birimi",
]

MUSTERI_HEADERS = ["Firma", "Yetkili", "Telefon", "Eposta", "Adres"]


@st.cache_resource
def get_sheet_client():
    creds_info = dict(st.secrets["gcp_service_account"])
    creds = Credentials.from_service_account_info(creds_info, scopes=SCOPES)
    return gspread.authorize(creds)


def get_spreadsheet():
    client = get_sheet_client()
    sheet_id = st.secrets["dinamiklab"]["sheet_id"]
    return client.open_by_key(sheet_id)


@st.cache_data(ttl=30)
def load_ws_df(ws_name: str) -> pd.DataFrame:
    sh = get_spreadsheet()
    ws = sh.worksheet(ws_name)
    rows = ws.get_all_values()
    if not rows:
        return pd.DataFrame()
    headers = rows[0]
    data = rows[1:]
    return pd.DataFrame(data, columns=headers)


def append_row(ws_name: str, row_values: list):
    sh = get_spreadsheet()
    ws = sh.worksheet(ws_name)
    ws.append_row(row_values, value_input_option="USER_ENTERED")
    load_ws_df.clear()


def login_screen():
    st.title("Dinamiklab Teklif Asistanı")
    st.caption("DINAMIKLAB_DB ile ortak (append-only) çalışma modu — Paraşüt devre dışı.")

    with st.form("login_form"):
        username = st.text_input("Kullanıcı adı").strip()
        password = st.text_input("Şifre", type="password").strip()
        submitted = st.form_submit_button("Giriş Yap")

    if submitted:
        users_df = load_ws_df("kullanicilar")
        if users_df.empty:
            st.error("kullanicilar sekmesi okunamadı.")
            return
        match = users_df[
            (users_df["kullanici_adi"].astype(str).str.strip() == username)
            & (users_df["sifre"].astype(str).str.strip() == password)
        ]
        if not match.empty:
            user = match.iloc[0].to_dict()
            st.session_state["user"] = user
            st.rerun()
        else:
            st.error("Kullanıcı adı veya şifre hatalı.")


def main_app(user: dict):
    with st.sidebar:
        st.markdown(f"**{user.get('ad_soyad', user.get('kullanici_adi'))}**")
        st.caption(f"Rol: {user.get('rol', 'personel')}")
        if st.button("Önbelleği Yenile"):
            load_ws_df.clear()
            st.rerun()
        if st.button("Çıkış"):
            st.session_state.pop("user", None)
            st.rerun()

    st.title("Teklif Oluştur & Kaydet")
    musteriler_df = load_ws_df("musteriler")
    teklifler_df = load_ws_df("teklifler")

    tab_teklif, tab_musteri, tab_gecmis = st.tabs(
        ["Yeni Teklif", "Yeni Müşteri", "Son Teklifler"]
    )

    with tab_teklif:
        firma_list = (
            sorted(
                [
                    f
                    for f in musteriler_df.get("Firma", pd.Series(dtype=str))
                    .dropna()
                    .astype(str)
                    .unique()
                    if f.strip()
                ]
            )
            if not musteriler_df.empty
            else []
        )

        secili_firma = st.selectbox("Kayıtlı Müşteri Seç", [""] + firma_list)
        m_row = {}
        if secili_firma and not musteriler_df.empty:
            hit = musteriler_df[musteriler_df["Firma"] == secili_firma]
            if not hit.empty:
                m_row = hit.iloc[0].to_dict()

        with st.form("teklif_form"):
            c1, c2 = st.columns(2)
            firma = c1.text_input("Firma", value=m_row.get("Firma", ""))
            yetkili = c2.text_input("Yetkili", value=m_row.get("Yetkili", ""))

            c3, c4, c5 = st.columns(3)
            telefon = c3.text_input("Telefon", value=m_row.get("Telefon", ""))
            eposta = c4.text_input("Eposta", value=m_row.get("Eposta", ""))
            adres = c5.text_input("Adres", value=m_row.get("Adres", ""))

            st.divider()
            k1, k2, k3 = st.columns(3)
            urun_kodu = k1.text_input("Ürün kodu", placeholder="Örn: DNMK00071")
            urun_ismi = k2.text_input("Ürün ismi", placeholder="Örn: BEHER - CAM - KISA FORM")
            ozellik = k3.text_input("Özellik", placeholder="Örn: 600 ml")

            f1, f2, f3 = st.columns(3)
            adet = f1.number_input("Adet", min_value=1, value=1, step=1)
            birim_fiyat = f2.number_input("Birim Fiyat", min_value=0.0, value=0.0, step=0.01)
            para_birimi = f3.selectbox("Para birimi", ["EUR", "TRY", "USD"])

            kaydet = st.form_submit_button("Teklifi DINAMIKLAB_DB'ye Ekle")

        if kaydet:
            if not firma.strip() or not urun_ismi.strip():
                st.warning("Firma ve Ürün ismi zorunlu.")
            else:
                now = datetime.now()
                teklif_no = f"DL-{now.strftime('%Y%m%d-%H%M%S')}-{uuid.uuid4().hex[:4].upper()}"
                toplam = round(float(adet) * float(birim_fiyat), 2)
                row = [
                    teklif_no,
                    now.strftime("%Y-%m-%d"),
                    user.get("kullanici_adi", "admin"),
                    firma.strip(),
                    yetkili.strip(),
                    telefon.strip(),
                    eposta.strip(),
                    adres.strip(),
                    urun_kodu.strip(),
                    urun_ismi.strip(),
                    ozellik.strip(),
                    int(adet),
                    float(birim_fiyat),
                    toplam,
                    para_birimi,
                ]
                append_row("teklifler", row)
                st.success(f"Kaydedildi: {teklif_no} (Toplam: {toplam} {para_birimi})")

    with tab_musteri:
        with st.form("musteri_form"):
            m_firma = st.text_input("Firma *")
            m_yetkili = st.text_input("Yetkili")
            m_tel = st.text_input("Telefon")
            m_mail = st.text_input("Eposta")
            m_adres = st.text_input("Adres")
            m_kaydet = st.form_submit_button("Müşteriyi Ekle")

        if m_kaydet:
            if not m_firma.strip():
                st.warning("Firma adı zorunlu.")
            else:
                append_row(
                    "musteriler",
                    [
                        m_firma.strip(),
                        m_yetkili.strip(),
                        m_tel.strip(),
                        m_mail.strip(),
                        m_adres.strip(),
                    ],
                )
                st.success(f"Müşteri eklendi: {m_firma.strip()}")

    with tab_gecmis:
        if teklifler_df.empty:
            st.info("Henüz teklif kaydı yok.")
        else:
            st.dataframe(teklifler_df.tail(50), use_container_width=True)


if "user" not in st.session_state:
    login_screen()
else:
    main_app(st.session_state["user"])
