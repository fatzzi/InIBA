from datetime import time
from functools import lru_cache

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    database_url: str = "sqlite:///./iniba_dev.db"
    jwt_secret: str = "change-me"
    jwt_expire_hours: int = 24
    allowed_email_domain: str = "khi.iba.edu.pk"
    otp_expire_minutes: int = 10
    otp_max_attempts: int = 5
 # SCRUM-20: SMTP email sending + resend cooldown
    smtp_host: str = ""  # empty = dev mode: print the OTP instead of emailing it
    smtp_port: int = 587
    smtp_username: str = ""
    smtp_password: str = ""
    smtp_from_email: str = "no-reply@iniba.local"
    smtp_use_tls: bool = True
    # Brevo HTTP API (preferred over SMTP when set). SMTP_FROM_EMAIL must be a verified sender in Brevo.
    brevo_api_key: str = ""
    email_from_name: str = "InIBA"
    otp_resend_cooldown_seconds: int = 60
    # SCRUM-76: one shared database + image bucket behind one public backend.
    # "development" (your laptop) or "production" (the hosted API everyone's app uses). Production refuses to
    # start with unsafe settings; see production_problems().
    environment: str = "development"
    # Extra browser origins allowed to call the API (comma-separated), e.g. a Flutter web build. Phones need none.
    cors_origins: str = ""
    # "local" keeps images in backend/media (that machine only); "supabase" uploads to a shared public bucket.
    image_store: str = "local"
    supabase_url: str = ""  # e.g. https://abcdxyz.supabase.co
    supabase_service_key: str = ""  # service_role key. Secret: .env only, never commit
    supabase_bucket: str = "media"  # must be a *public* bucket
    # SCRUM-42: the daily IBA Moment opens at a random time between these campus-time (Karachi) hours
    moment_earliest: time = time(9, 0)
    moment_latest: time = time(21, 0)
    moment_duration_seconds: int = 120
    # SCRUM-82: push "your IBA Moment is open". FIREBASE_CREDENTIALS is the Firebase service-account JSON (the whole
    # file's contents; secret, .env / Render only). Empty = dev mode: the push is written to the log instead.
    firebase_credentials: str = ""
    # How often the API checks for windows that just opened. 0 turns the checker off (tests do this).
    moment_push_interval_seconds: int = 30
    #moderation 
    sightengine_api_user: str = "230974553"      # Sightengine dashboard > API user. Empty = moderation off (dev and tests)
    sightengine_api_secret: str = "jcUoDKosE9KCXoLL2SuormFnWGs8sS7J "    # secret: .env only, never commit
    # SCRUM-56: end-to-end tests run the real app against a local backend and can't read the OTP email or the
    # backend's terminal. A 6-digit value here makes every new OTP this code. Test/local backends only:
    # ignored when ENVIRONMENT=production, and production refuses to start while it is set.
    dev_fixed_otp: str = ""
    # SCRUM-81: the contact email shown on Help & FAQ (Deliverable 3 6.2.8). Not named in the docs yet: the team
    # sets it (Render > Environment). Empty = the FAQ is shown without a contact line.
    support_email: str = ""

    @model_validator(mode="after")
    def _moment_hours_fit(self) -> "Settings":
        def seconds(t: time) -> int:
            return t.hour * 3600 + t.minute * 60 + t.second

        room = seconds(self.moment_latest) - seconds(self.moment_earliest)
        if self.moment_duration_seconds <= 0 or room < self.moment_duration_seconds:
            raise ValueError("MOMENT_EARLIEST to MOMENT_LATEST must fit MOMENT_DURATION_SECONDS")
        return self

    def production_problems(self) -> list[str]:
        """Settings that would break or endanger a public deployment. Empty means safe to start."""
        if self.environment != "production":
            return []
        problems = []
        if not self.sightengine_api_user or not self.sightengine_api_secret:
            problems.append("SIGHTENGINE_API_USER and SIGHTENGINE_API_SECRET are required so uploaded images are moderated")
        if self.jwt_secret == "change-me" or len(self.jwt_secret) < 32:
            problems.append("JWT_SECRET must be a random value of 32+ characters")
        if self.database_url.startswith("sqlite"):
            problems.append("DATABASE_URL must point at the hosted Postgres, not SQLite")
        if self.image_store != "supabase" or not self.supabase_url or not self.supabase_service_key:
            problems.append("IMAGE_STORE=supabase with SUPABASE_URL and SUPABASE_SERVICE_KEY is required")
        if not self.smtp_host and not self.brevo_api_key:
            problems.append("BREVO_API_KEY (or SMTP_HOST) must be set so real users receive their OTP emails")
        if self.dev_fixed_otp:
            problems.append("DEV_FIXED_OTP is for end-to-end tests only; remove it")
        return problems


@lru_cache
def get_settings() -> Settings:
    return Settings()
