import json, os, smtplib, ssl, sys, socket
from email.message import EmailMessage

def main():
    try:
        payload = json.load(sys.stdin)
        with smtplib.SMTP_SSL('smtp.gmail.com', 465, context=ssl.create_default_context(), timeout=30) as smtp:
            smtp.login(os.environ['GMAIL_SENDER'], os.environ['GMAIL_APP_PASSWORD'].replace(' ', ''))
            if payload.get('check_only') is True:
                return 0
            message = EmailMessage()
            message['From'] = os.environ['GMAIL_SENDER']
            message['To'] = payload['to']
            message['Subject'] = payload['subject']
            message.set_content(payload['body'])
            if smtp.send_message(message):
                raise smtplib.SMTPRecipientsRefused({})
        return 0
    except Exception as error:
        # Fixed codes only, never provider text or credentials.
        if isinstance(error, smtplib.SMTPAuthenticationError): code = 'SMTP_AUTH_REJECTED'
        elif isinstance(error, ssl.SSLCertVerificationError): code = 'SMTP_CERT_UNTRUSTED'
        elif isinstance(error, smtplib.SMTPRecipientsRefused): code = 'SMTP_RECIPIENT_REJECTED'
        elif isinstance(error, smtplib.SMTPSenderRefused): code = 'SMTP_SENDER_REJECTED'
        elif isinstance(error, smtplib.SMTPDataError): code = 'SMTP_MESSAGE_REJECTED'
        elif isinstance(error, (TimeoutError, socket.timeout)): code = 'SMTP_TIMEOUT'
        elif isinstance(error, (OSError, smtplib.SMTPConnectError, smtplib.SMTPServerDisconnected)): code = 'SMTP_CONNECTION_FAILED'
        else: code = 'SMTP_UNCLASSIFIED'
        print(json.dumps({'code': code}))
        return 1

if __name__ == '__main__':
    sys.exit(main())
