import json, os, smtplib, ssl, sys
from email.message import EmailMessage

try:
    payload = json.load(sys.stdin)
    message = EmailMessage()
    message['From'] = os.environ['GMAIL_SENDER']
    message['To'] = payload['to']
    message['Subject'] = payload['subject']
    message.set_content(payload['body'])
    with smtplib.SMTP_SSL('smtp.gmail.com', 465, context=ssl.create_default_context(), timeout=30) as smtp:
        smtp.login(os.environ['GMAIL_SENDER'], os.environ['GMAIL_APP_PASSWORD'].replace(' ', ''))
        refused = smtp.send_message(message)
        if refused:
            raise RuntimeError('Recipient refused')
except Exception:
    # Never print credentials, recipient addresses, payment information or SMTP transcript.
    print('Email acceptance could not be confirmed.', file=sys.stderr)
    sys.exit(1)
