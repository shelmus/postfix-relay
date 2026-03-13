Send-MailMessage -SmtpServer "localhost" -Port 587 -UseSsl -Credential (Get-Credential) -From "sender@relay.local" -To "recipient@example.com" -Subject "Test Email" -Body "Postfix relay test."
