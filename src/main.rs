use lettre::message::Mailbox;
use lettre::message::header::ContentType;
use lettre::transport::smtp::Error as LettreError;
use lettre::transport::smtp::authentication::Credentials;
use lettre::transport::smtp::response::Response as LettreResponse;
use lettre::{Message, SmtpTransport, Transport};
use rand::Rng;
use rand::distr::Alphanumeric;
use reqwest::header::{HeaderMap, HeaderValue};
use rocket::form::{Form, FromForm};
use rocket::http::Status;
use rocket::response::content::RawHtml;
use rocket::tokio::sync::Mutex;
use rocket::*;
use serde_json::{Value, json};
use std::collections::HashMap;
use std::env;

type Db = Mutex<HashMap<String, Vec<User>>>;

#[derive(FromForm)]
struct FormData {
    email_addr: String,
    action: String,
}

enum User {
    Email(String),
    Subscribe(bool),
}

impl User {
    fn email(&self) -> &String {
        if let Self::Email(email_addr) = self {
            email_addr
        } else {
            panic!()
        }
    }

    fn subscribe(&self) -> &bool {
        if let Self::Subscribe(subscribe) = self {
            subscribe
        } else {
            panic!()
        }
    }
}

fn subscribe_str(subscribe: bool, stalwart: bool, past: bool) -> &'static str {
    if subscribe {
        if stalwart {
            "addItem"
        } else if past {
            "subscribed"
        } else {
            "subscription"
        }
    } else {
        if stalwart {
            "removeItem"
        } else if past {
            "unsubscribed"
        } else {
            "unsubscription"
        }
    }
}

#[get("/")]
fn index() -> RawHtml<String> {
    let html = include_str!("../static/index.html").replace("%NAME%", &get_config("NAME"));
    RawHtml(html)
}

#[post("/list", data = "<form>")]
async fn list(form: Form<FormData>, db: &State<Db>) -> (Status, String) {
    match form.action.as_str() {
        "Subscribe" => send_verification(&form.email_addr, true, db).await,
        "Unsubscribe" => send_verification(&form.email_addr, false, db).await,
        _ => (Status::BadRequest, "Invalid action".to_string()),
    }
}

async fn send_verification(
    email_addr: &String,
    subscribe: bool,
    db: &State<Db>,
) -> (Status, String) {
    let link = format!(
        "{}/verify/{}",
        get_config("BASE_URL"),
        generate_link(&email_addr, &subscribe, db).await
    );
    let body = include_str!("../static/email_verify.txt")
        .replace("%NAME%", &get_config("NAME"))
        .replace("%ACTION%", subscribe_str(subscribe, false, false))
        .replace("%LINK%", &link);
    let mailer = send_email(email_addr, body, "Mailing List Verification".to_string());
    match mailer {
        Ok(_) => (
            Status::Ok,
            "Verification email has been sent out.".to_string(),
        ),
        Err(_) => (
            Status::InternalServerError,
            "Server was unable to send verification email.".to_string(),
        ),
    }
}

fn send_email(to: &String, body: String, subject: String) -> Result<LettreResponse, LettreError> {
    let from = get_config("SMTP_FROM").parse().unwrap();
    let reply_to = get_config("SMTP_REPLY_TO").parse().unwrap();

    let email = Message::builder()
        .from(Mailbox::new(None, from))
        .reply_to(Mailbox::new(None, reply_to))
        .to(Mailbox::new(None, to.parse().unwrap()))
        .subject(subject)
        .header(ContentType::TEXT_PLAIN)
        .body(body)
        .unwrap();

    let creds = Credentials::new(get_config("SMTP_USERNAME"), get_config("SMTP_PASSWORD"));
    let mailer = SmtpTransport::relay(&get_config("SMTP_HOST"))
        .unwrap()
        .credentials(creds)
        .build();

    mailer.send(&email)
}

async fn generate_link(email: &String, subscribe: &bool, db: &State<Db>) -> String {
    let mut db = db.lock().await;
    let random_id: String = rand::rng()
        .sample_iter(&Alphanumeric)
        .take(24)
        .map(char::from)
        .collect();

    if db.contains_key(&random_id) {
        panic!("ID already in database.")
    }

    db.insert(
        random_id.to_owned(),
        vec![
            User::Email(email.to_owned()),
            User::Subscribe(subscribe.to_owned()),
        ],
    );

    random_id
}

#[get("/verify/<id>")]
async fn verify(id: &str, db: &State<Db>) -> (Status, String) {
    let mut db = db.lock().await;

    match db.get(id) {
        Some(user) => {
            let email = user[0].email();
            let subscribe = user[1].subscribe();

            let mut headers = HeaderMap::new();
            let api_key = format!("Bearer {}", get_config("SW_KEY"));
            let api_key = HeaderValue::from_str(&api_key).unwrap();
            headers.insert("Authorization", api_key);

            let action = subscribe_str(*subscribe, true, false);
            let json =
                json!([{"action": action, "field": "externalMembers", "value": email}]).to_string();

            let url = get_config("SW_URL");

            let client = reqwest::Client::new();
            let res = client.patch(url).body(json).headers(headers).send().await;
            match res {
                Ok(res) => {
                    let res: Value =
                        serde_json::from_str(res.text().await.unwrap().as_str()).unwrap();
                    match res.get("data") {
                        Some(_) => {
                            let action = subscribe_str(*subscribe, false, true);
                            let msg = format!("You have successfully {} the mailinig list", action);
                            let body = include_str!("../static/email_info.txt")
                                .replace("%ACTION%", action)
                                .replace("%NAME%", &get_config("NAME"))
                                .replace("%LINK%", &get_config("BASE_URL"));
                            let _ = send_email(
                                email,
                                body,
                                format!("Mailing List successfully {}", action),
                            );
                            db.remove(id);
                            (Status::Ok, msg)
                        }
                        None => (
                            Status::InternalServerError,
                            format!("Error from Stalwart {}", res["status"]),
                        ),
                    }
                }
                Err(_) => (
                    Status::InternalServerError,
                    "Invalid response received from Stalwart".to_string(),
                ),
            }
        }
        None => (
            Status::NotFound,
            "ID not found. Please try subscribing/unsubscribing again later.".to_string(),
        ),
    }
}

fn get_config(name: &str) -> String {
    let key = format!("LIST_MGR_{}", name);
    env::var(key).unwrap()
}

#[launch]
fn rocket() -> _ {
    let db: Db = Mutex::new(HashMap::new());

    rocket::build()
        .manage(db)
        .mount("/", routes![index, list, verify])
}
