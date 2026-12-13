"""Sends email through SMTP. Settings come from backend/.env:

    SMTP_HOST       e.g. smtp.gmail.com
    SMTP_PORT       587 (STARTTLS) or 465 (SSL)
    SMTP_USERNAME   the sending account
    SMTP_PASSWORD   for Gmail, an App Password (not your normal password)
    SMTP_FROM       e.g. "OOTD <your.address@gmail.com>" (defaults to SMTP_USERNAME)

If SMTP_HOST is not set, emails are written to backend/outbox/ instead so the
password-reset flow can still be tried locally. Nothing is delivered in that case.
"""
import logging
import os
import smtplib
import ssl
from datetime import datetime
from email.message import EmailMessage
from pathlib import Path

from dotenv import load_dotenv

load_dotenv()
log = logging.getLogger("ootd.mail")
OUTBOX = Path(__file__).resolve().parent.parent / "outbox"


class EmailError(Exception):
    pass


def smtp_configured() -> bool:
    return bool(os.getenv("SMTP_HOST"))


def send_email(to: str, subject: str, text: str, html: str | None = None) -> str:
    """Send one email. Returns "smtp" or "outbox". Raises EmailError if SMTP fails."""
    message = EmailMessage()
    sender = os.getenv("SMTP_FROM") or os.getenv("SMTP_USERNAME") or "OOTD <no-reply@localhost>"
    message["From"] = sender
    message["To"] = to
    message["Subject"] = subject
    message.set_content(text)
    if html:
        message.add_alternative(html, subtype="html")

    if not smtp_configured():
        OUTBOX.mkdir(exist_ok=True)
        path = OUTBOX / f"{datetime.now():%Y%m%d-%H%M%S-%f}.eml"
        path.write_bytes(bytes(message))
        log.warning("SMTP is not configured: email saved to %s (not delivered)", path.name)
        return "outbox"

    host = os.getenv("SMTP_HOST")
    port = int(os.getenv("SMTP_PORT", "587"))
    username = os.getenv("SMTP_USERNAME")
    password = os.getenv("SMTP_PASSWORD")
    context = ssl.create_default_context()
    try:
        if port == 465:
            with smtplib.SMTP_SSL(host, port, context=context, timeout=20) as smtp:
                if username:
                    smtp.login(username, password or "")
                smtp.send_message(message)
        else:
            with smtplib.SMTP(host, port, timeout=20) as smtp:
                smtp.starttls(context=context)
                if username:
                    smtp.login(username, password or "")
                smtp.send_message(message)
    except (smtplib.SMTPException, OSError) as e:
        log.error("Could not send email: %s", type(e).__name__)  # no credentials in logs
        raise EmailError("Could not send the email") from e
    return "smtp"
