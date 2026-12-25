// FRB executes these blocking calls on its worker pool. No credentials in errors.
pub fn mailbox(user: String, password: String, sent: bool) -> Result<String, String> {
    crate::mail::list(&user, &password, sent)
}
pub fn read_message(
    user: String,
    password: String,
    sent: bool,
    uid: u32,
    validity: u32,
) -> Result<String, String> {
    crate::mail::read(&user, &password, sent, uid, validity)
}
pub fn mark_unread(
    user: String,
    password: String,
    uid: u32,
    validity: u32,
) -> Result<(), String> {
    crate::mail::mark_unread(&user, &password, uid, validity)
}
pub fn send_message(
    user: String,
    password: String,
    to: String,
    subject: String,
    body: String,
    thread: String,
) -> Result<bool, String> {
    crate::mail::send(&user, &password, &to, &subject, body, &thread)
}
