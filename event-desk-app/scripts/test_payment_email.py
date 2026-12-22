import contextlib, importlib.util, io, json, os, smtplib, unittest
from pathlib import Path
from unittest.mock import patch, MagicMock

spec = importlib.util.spec_from_file_location('sender', Path(__file__).with_name('send-payment-email.py'))
sender = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sender)

class SenderTests(unittest.TestCase):
    def invoke(self, payload, failure=None):
        smtp = MagicMock()
        smtp.login.side_effect = failure
        output = io.StringIO()
        with patch.dict(os.environ, {'GMAIL_SENDER':'dummy@example.com','GMAIL_APP_PASSWORD':'secret'}), patch.object(sender.sys, 'stdin', io.StringIO(json.dumps(payload))), patch.object(sender.smtplib, 'SMTP_SSL') as connect, contextlib.redirect_stdout(output):
            connect.return_value.__enter__.return_value = smtp
            smtp.send_message.return_value = {}
            status = sender.main()
        return status, output.getvalue(), smtp

    def test_login_check_never_submits_message(self):
        status, output, smtp = self.invoke({'check_only':True})
        self.assertEqual(status, 0)
        smtp.login.assert_called_once()
        smtp.send_message.assert_not_called()

    def test_auth_failure_redacts_provider_text(self):
        status, output, smtp = self.invoke({'check_only':True}, smtplib.SMTPAuthenticationError(535,b'secret dummy@example.com'))
        self.assertEqual(status, 1)
        self.assertEqual(json.loads(output), {'code':'SMTP_AUTH_REJECTED'})
        smtp.send_message.assert_not_called()

    def test_actual_send_uses_message(self):
        status, output, smtp = self.invoke({'to':'dummy@example.com','subject':'Test','body':'Dummy'})
        self.assertEqual(status, 0)
        smtp.send_message.assert_called_once()

if __name__ == '__main__': unittest.main()
