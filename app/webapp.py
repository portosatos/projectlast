"""PawCare - Veterinary Clinic Management System (web layer).

Flask + Jinja2 + plain SQL. No ORM: every query in this file is the SQL that
actually runs, which is the point of the course.

Access control is enforced twice:
  * here, by the @roles(...) decorator and by ownership checks;
  * in the database, by GRANT/REVOKE and Row Level Security (sql/05_security.sql).

Start with:  ./run.sh      (or: FLASK_APP=app/webapp.py flask run)
"""

from __future__ import annotations

import os
from datetime import date, datetime, timedelta
from functools import wraps

from flask import (Flask, abort, flash, g, redirect, render_template, request,
                   session, url_for)

import db
from security import hash_password, verify_password

app = Flask(__name__)
app.config["SECRET_KEY"] = os.environ.get("PAWCARE_SECRET", "dev-secret-change-me")
app.config["JSON_AS_ASCII"] = False

ROLE_TITLES = {
    "admin": "Администратор",
    "veterinarian": "Ветеринарный врач",
    "receptionist": "Регистратор",
    "owner": "Владелец животного",
}

APPOINTMENT_STATUS_RU = {
    "scheduled": "запланирован",
    "confirmed": "подтверждён",
    "in_progress": "идёт приём",
    "completed": "завершён",
    "cancelled": "отменён",
    "no_show": "неявка",
}

INVOICE_STATUS_RU = {
    "draft": "черновик",
    "issued": "выставлен",
    "partially_paid": "частично оплачен",
    "paid": "оплачен",
    "cancelled": "аннулирован",
}

PAYMENT_METHOD_RU = {
    "cash": "наличные",
    "card": "карта",
    "bank_transfer": "перевод",
    "insurance": "страховка",
}


# ---------------------------------------------------------------------------
# Connection per request
# ---------------------------------------------------------------------------

def get_conn():
    if "conn" not in g:
        g.conn = db.connect()
    return g.conn


@app.teardown_appcontext
def close_conn(exc):
    conn = g.pop("conn", None)
    if conn is not None:
        try:
            if exc:
                conn.rollback()
        finally:
            conn.close()


def actor() -> str:
    """Identity written into audit_log by the database triggers."""
    if "user" in session:
        u = session["user"]
        return f"{u['email']} ({u['role']})"
    return "anonymous"


def q(sql, params=()):
    return db.query(get_conn(), sql, params, actor())


def q1(sql, params=()):
    return db.query_one(get_conn(), sql, params, actor())


def sc(sql, params=()):
    return db.scalar(get_conn(), sql, params, actor())


def ex(sql, params=()):
    return db.execute(get_conn(), sql, params, actor())


def fn(sql, params=()):
    return db.call(get_conn(), sql, params, actor())


# ---------------------------------------------------------------------------
# Authentication and authorization
# ---------------------------------------------------------------------------

def login_required(view):
    @wraps(view)
    def wrapper(*a, **kw):
        if "user" not in session:
            return redirect(url_for("login", next=request.path))
        return view(*a, **kw)
    return wrapper


def roles(*allowed):
    """Allow the view only for the listed application roles."""
    def decorator(view):
        @wraps(view)
        @login_required
        def wrapper(*a, **kw):
            if session["user"]["role"] not in allowed:
                abort(403)
            return view(*a, **kw)
        return wrapper
    return decorator


def current_owner_id():
    return session["user"].get("owner_id")


def owner_may_see_pet(pet_id: int) -> bool:
    """A client may only open their own patients."""
    if session["user"]["role"] != "owner":
        return True
    return bool(sc("SELECT 1 FROM pets WHERE pet_id = %s AND owner_id = %s",
                   (pet_id, current_owner_id())))


@app.context_processor
def template_globals():
    return {
        "current_user": session.get("user"),
        "ROLE_TITLES": ROLE_TITLES,
        "APPT_RU": APPOINTMENT_STATUS_RU,
        "INV_RU": INVOICE_STATUS_RU,
        "PAY_RU": PAYMENT_METHOD_RU,
        "today": date.today(),
    }


@app.template_filter("money")
def money(value):
    if value is None:
        return "—"
    return f"{float(value):,.2f}".replace(",", " ") + " сом"


@app.template_filter("dt")
def dt(value, fmt="%d.%m.%Y %H:%M"):
    if value is None:
        return "—"
    if isinstance(value, (datetime, date)):
        return value.strftime(fmt if isinstance(value, datetime) else "%d.%m.%Y")
    return str(value)


@app.errorhandler(403)
def forbidden(_):
    return render_template("403.html"), 403


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        email = (request.form.get("email") or "").strip().lower()
        password = request.form.get("password") or ""

        row = q1("""
            SELECT u.user_id, u.email, u.password_hash, u.full_name, u.is_active,
                   r.code AS role,
                   (SELECT vet_id   FROM veterinarians v WHERE v.user_id = u.user_id) AS vet_id,
                   (SELECT owner_id FROM owners        o WHERE o.user_id = u.user_id) AS owner_id
            FROM users u
            JOIN roles r ON r.role_id = u.role_id
            WHERE lower(u.email) = %s
        """, (email,))

        if not row or not verify_password(password, row["password_hash"]):
            flash("Неверный email или пароль", "error")
        elif not row["is_active"]:
            flash("Учётная запись отключена", "error")
        else:
            session["user"] = {
                "id": row["user_id"], "email": row["email"],
                "full_name": row["full_name"], "role": row["role"],
                "vet_id": row["vet_id"], "owner_id": row["owner_id"],
            }
            ex("UPDATE users SET last_login_at = now() WHERE user_id = %s", (row["user_id"],))
            return redirect(request.args.get("next") or url_for("dashboard"))

    return render_template("login.html")


@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


# ---------------------------------------------------------------------------
# Dashboard
# ---------------------------------------------------------------------------

@app.route("/")
@login_required
def dashboard():
    role = session["user"]["role"]

    if role == "owner":
        return redirect(url_for("my_area"))

    stats = q1("""
        SELECT (SELECT count(*) FROM pets   WHERE is_active)                      AS pets,
               (SELECT count(*) FROM owners WHERE is_active)                      AS owners,
               (SELECT count(*) FROM appointments
                 WHERE scheduled_at::date = CURRENT_DATE)                         AS today_appointments,
               (SELECT count(*) FROM appointments
                 WHERE scheduled_at::date = CURRENT_DATE
                   AND status IN ('scheduled','confirmed','in_progress'))         AS today_open,
               (SELECT count(*) FROM visits WHERE visit_date::date = CURRENT_DATE) AS today_visits,
               (SELECT COALESCE(SUM(amount), 0) FROM payments
                 WHERE paid_at::date = CURRENT_DATE)                              AS today_revenue,
               (SELECT COALESCE(SUM(total - paid_amount), 0) FROM invoices
                 WHERE status IN ('issued','partially_paid'))                     AS receivable
    """)

    if role == "veterinarian":
        schedule = q("""
            SELECT * FROM v_vet_schedule
            WHERE vet_id = %s AND scheduled_at::date = CURRENT_DATE
            ORDER BY scheduled_at
        """, (session["user"]["vet_id"],))
    else:
        schedule = q("""
            SELECT * FROM v_vet_schedule
            WHERE scheduled_at::date = CURRENT_DATE
            ORDER BY scheduled_at
        """)

    reminders = q("""
        SELECT * FROM v_reminders
        WHERE due_date <= CURRENT_DATE + 14
        ORDER BY due_date
        LIMIT 12
    """)

    alerts = q("SELECT * FROM v_stock_alerts ORDER BY stock_qty LIMIT 8")

    return render_template("dashboard.html", stats=stats, schedule=schedule,
                           reminders=reminders, alerts=alerts)


# ---------------------------------------------------------------------------
# Clients and patients
# ---------------------------------------------------------------------------

@app.route("/owners")
@roles("admin", "receptionist", "veterinarian")
def owners_list():
    search = (request.args.get("q") or "").strip()
    if search:
        rows = q("""
            SELECT b.*, o.city
            FROM v_owner_balance b
            JOIN owners o ON o.owner_id = b.owner_id
            WHERE b.full_name ILIKE %s OR b.phone LIKE %s
            ORDER BY b.full_name
            LIMIT 100
        """, (f"%{search}%", f"%{search}%"))
    else:
        rows = q("""
            SELECT b.*, o.city
            FROM v_owner_balance b
            JOIN owners o ON o.owner_id = b.owner_id
            ORDER BY b.balance_due DESC, b.full_name
            LIMIT 100
        """)
    return render_template("owners.html", owners=rows, search=search)


@app.route("/owners/new", methods=["GET", "POST"])
@roles("admin", "receptionist")
def owner_new():
    if request.method == "POST":
        f = request.form
        try:
            owner_id = fn("""
                INSERT INTO owners (full_name, phone, email, address, city, notes)
                VALUES (%s, %s, NULLIF(%s,''), NULLIF(%s,''), %s, NULLIF(%s,''))
                RETURNING owner_id
            """, (f["full_name"].strip(), f["phone"].strip(), f.get("email", ""),
                  f.get("address", ""), f.get("city") or "Бишкек", f.get("notes", "")))
            flash("Владелец добавлен", "ok")
            return redirect(url_for("owner_card", owner_id=owner_id))
        except Exception as exc:
            get_conn().rollback()
            flash(db.db_error_message(exc), "error")
    return render_template("owner_form.html")


@app.route("/owners/<int:owner_id>")
@roles("admin", "receptionist", "veterinarian")
def owner_card(owner_id):
    owner = q1("SELECT * FROM owners WHERE owner_id = %s", (owner_id,))
    if not owner:
        abort(404)
    balance = q1("SELECT * FROM v_owner_balance WHERE owner_id = %s", (owner_id,))
    pets = q("SELECT * FROM v_pet_card WHERE owner_id = %s ORDER BY pet_name", (owner_id,))
    invoices = q("""
        SELECT invoice_id, invoice_no, issued_at, due_date, status, total, paid_amount
        FROM invoices WHERE owner_id = %s
        ORDER BY issued_at DESC LIMIT 20
    """, (owner_id,))
    return render_template("owner_card.html", owner=owner, balance=balance,
                           pets=pets, invoices=invoices)


@app.route("/pets")
@roles("admin", "receptionist", "veterinarian")
def pets_list():
    search = (request.args.get("q") or "").strip()
    if search:
        rows = q("""
            SELECT * FROM v_pet_card
            WHERE pet_name ILIKE %s OR owner_name ILIKE %s OR owner_phone LIKE %s
            ORDER BY pet_name LIMIT 100
        """, (f"%{search}%", f"%{search}%", f"%{search}%"))
    else:
        rows = q("""
            SELECT * FROM v_pet_card WHERE is_active
            ORDER BY last_visit_at DESC NULLS LAST LIMIT 60
        """)
    return render_template("pets.html", pets=rows, search=search)


@app.route("/pets/new", methods=["GET", "POST"])
@roles("admin", "receptionist", "veterinarian")
def pet_new():
    species = q("SELECT * FROM species ORDER BY name_ru")
    breeds = q("SELECT * FROM breeds ORDER BY species_id, name_ru")
    owners = q("SELECT owner_id, full_name, phone FROM owners WHERE is_active ORDER BY full_name")

    if request.method == "POST":
        f = request.form
        try:
            pet_id = fn("""
                INSERT INTO pets (owner_id, species_id, breed_id, name, sex, birth_date,
                                  weight_kg, color, microchip_no, is_sterilized)
                VALUES (%s, %s, NULLIF(%s,'')::int, %s, %s, NULLIF(%s,'')::date,
                        NULLIF(%s,'')::numeric, NULLIF(%s,''), NULLIF(%s,''), %s)
                RETURNING pet_id
            """, (f["owner_id"], f["species_id"], f.get("breed_id", ""), f["name"].strip(),
                  f.get("sex") or "unknown", f.get("birth_date", ""), f.get("weight_kg", ""),
                  f.get("color", ""), f.get("microchip_no", ""),
                  bool(f.get("is_sterilized"))))
            flash("Пациент зарегистрирован", "ok")
            return redirect(url_for("pet_card", pet_id=pet_id))
        except Exception as exc:
            get_conn().rollback()
            flash(db.db_error_message(exc), "error")

    return render_template("pet_form.html", species=species, breeds=breeds,
                           owners=owners, preset_owner=request.args.get("owner_id", type=int))


@app.route("/pets/<int:pet_id>")
@login_required
def pet_card(pet_id):
    if not owner_may_see_pet(pet_id):
        abort(403)
    pet = q1("SELECT * FROM v_pet_card WHERE pet_id = %s", (pet_id,))
    if not pet:
        abort(404)
    visits = q("""
        SELECT * FROM v_visit_details WHERE pet_id = %s ORDER BY visit_date DESC LIMIT 30
    """, (pet_id,))
    vaccinations = q("""
        SELECT vc.administered_on, vc.next_due_on, vx.name_ru AS vaccine, vx.disease,
               vc.batch_number, u.full_name AS vet_name
        FROM vaccinations vc
        JOIN vaccines vx ON vx.vaccine_id = vc.vaccine_id
        JOIN veterinarians v ON v.vet_id = vc.vet_id
        JOIN users u ON u.user_id = v.user_id
        WHERE vc.pet_id = %s
        ORDER BY vc.administered_on DESC
    """, (pet_id,))
    exams = q("""
        SELECT exam_type, due_date, status, notes
        FROM scheduled_exams WHERE pet_id = %s ORDER BY due_date DESC
    """, (pet_id,))
    upcoming = q("""
        SELECT * FROM v_vet_schedule
        WHERE pet_id = %s AND scheduled_at >= LOCALTIMESTAMP
        ORDER BY scheduled_at
    """, (pet_id,))
    return render_template("pet_card.html", pet=pet, visits=visits,
                           vaccinations=vaccinations, exams=exams, upcoming=upcoming)


# ---------------------------------------------------------------------------
# Schedule and appointments
# ---------------------------------------------------------------------------

@app.route("/schedule")
@roles("admin", "receptionist", "veterinarian")
def schedule():
    day = request.args.get("day") or date.today().isoformat()
    vet_filter = request.args.get("vet_id", type=int)
    if session["user"]["role"] == "veterinarian":
        vet_filter = session["user"]["vet_id"]

    rows = q("""
        SELECT * FROM v_vet_schedule
        WHERE scheduled_at::date = %s::date
          AND (%s::int IS NULL OR vet_id = %s::int)
        ORDER BY scheduled_at, vet_name
    """, (day, vet_filter, vet_filter))

    vets = q("""
        SELECT v.vet_id, u.full_name, v.specialization, v.room_number
        FROM veterinarians v JOIN users u ON u.user_id = v.user_id
        ORDER BY u.full_name
    """)
    d = date.fromisoformat(day)
    return render_template("schedule.html", rows=rows, vets=vets, day=d,
                           prev_day=(d - timedelta(days=1)).isoformat(),
                           next_day=(d + timedelta(days=1)).isoformat(),
                           vet_filter=vet_filter)


@app.route("/appointments/new", methods=["GET", "POST"])
@roles("admin", "receptionist", "veterinarian")
def appointment_new():
    vets = q("""
        SELECT v.vet_id, u.full_name, v.specialization
        FROM veterinarians v JOIN users u ON u.user_id = v.user_id ORDER BY u.full_name
    """)
    pets = q("""
        SELECT pet_id, pet_name, species, owner_name, owner_phone
        FROM v_pet_card WHERE is_active ORDER BY pet_name
    """)

    if request.method == "POST":
        f = request.form
        try:
            appointment_id = fn(
                "SELECT sp_book_appointment(%s, %s, %s::timestamp, %s, %s, %s)",
                (f["pet_id"], f["vet_id"], f["scheduled_at"].replace("T", " "),
                 f.get("duration_minutes") or 30, f["reason"].strip(),
                 session["user"]["id"]))
            flash(f"Приём №{appointment_id} записан", "ok")
            return redirect(url_for("schedule", day=f["scheduled_at"][:10]))
        except Exception as exc:
            get_conn().rollback()
            flash(db.db_error_message(exc), "error")

    return render_template("appointment_form.html", vets=vets, pets=pets,
                           preset_pet=request.args.get("pet_id", type=int))


@app.route("/appointments/<int:appointment_id>/cancel", methods=["POST"])
@roles("admin", "receptionist")
def appointment_cancel(appointment_id):
    try:
        ex("""
            UPDATE appointments
               SET status = 'cancelled',
                   cancelled_reason = COALESCE(NULLIF(%s,''), 'Отменено регистратурой')
             WHERE appointment_id = %s
        """, (request.form.get("reason", ""), appointment_id))
        flash("Приём отменён", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(request.referrer or url_for("schedule"))


@app.route("/appointments/<int:appointment_id>/no-show", methods=["POST"])
@roles("admin", "receptionist")
def appointment_no_show(appointment_id):
    try:
        ex("UPDATE appointments SET status = 'no_show' WHERE appointment_id = %s",
           (appointment_id,))
        flash("Отмечена неявка", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(request.referrer or url_for("schedule"))


@app.route("/appointments/<int:appointment_id>/start", methods=["POST"])
@roles("admin", "veterinarian")
def appointment_start(appointment_id):
    try:
        visit_id = fn("SELECT sp_start_visit(%s, %s)",
                      (appointment_id, request.form.get("complaint") or "—"))
        return redirect(url_for("visit_card", visit_id=visit_id))
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
        return redirect(request.referrer or url_for("schedule"))


# ---------------------------------------------------------------------------
# Medical records
# ---------------------------------------------------------------------------

@app.route("/visits")
@roles("admin", "receptionist", "veterinarian")
def visits_list():
    if session["user"]["role"] == "veterinarian":
        rows = q("""
            SELECT * FROM v_visit_details WHERE vet_id = %s
            ORDER BY visit_date DESC LIMIT 60
        """, (session["user"]["vet_id"],))
    else:
        rows = q("SELECT * FROM v_visit_details ORDER BY visit_date DESC LIMIT 60")
    return render_template("visits.html", visits=rows)


@app.route("/visits/<int:visit_id>")
@login_required
def visit_card(visit_id):
    visit = q1("SELECT * FROM v_visit_details WHERE visit_id = %s", (visit_id,))
    if not visit:
        abort(404)
    if not owner_may_see_pet(visit["pet_id"]):
        abort(403)

    diagnoses = q("""
        SELECT dc.code, dc.name_ru, dc.category, vd.is_primary, vd.severity, vd.notes,
               vd.diagnosis_id
        FROM visit_diagnoses vd
        JOIN diagnosis_catalog dc ON dc.diagnosis_id = vd.diagnosis_id
        WHERE vd.visit_id = %s
        ORDER BY vd.is_primary DESC, dc.name_ru
    """, (visit_id,))
    services = q("""
        SELECT vs.visit_service_id, s.code, s.name_ru, vs.quantity, vs.unit_price,
               vs.quantity * vs.unit_price AS line_total
        FROM visit_services vs JOIN services s ON s.service_id = vs.service_id
        WHERE vs.visit_id = %s ORDER BY s.name_ru
    """, (visit_id,))
    prescriptions = q("""
        SELECT pr.prescription_id, m.name_ru, m.form, pr.dosage, pr.frequency,
               pr.duration_days, pr.quantity, pr.unit_price, pr.is_dispensed,
               pr.quantity * pr.unit_price AS line_total
        FROM prescriptions pr JOIN medications m ON m.medication_id = pr.medication_id
        WHERE pr.visit_id = %s ORDER BY m.name_ru
    """, (visit_id,))

    editable = session["user"]["role"] in ("admin", "veterinarian")
    catalog = {}
    if editable:
        catalog = {
            "diagnoses": q("SELECT diagnosis_id, code, name_ru, category FROM diagnosis_catalog ORDER BY category, name_ru"),
            "services": q("SELECT service_id, code, name_ru, price FROM services WHERE is_active ORDER BY category, name_ru"),
            "medications": q("SELECT medication_id, name_ru, form, price, stock_qty FROM medications WHERE is_active ORDER BY name_ru"),
            "vaccines": q("SELECT vaccine_id, name_ru, disease, price FROM vaccines ORDER BY name_ru"),
        }
    return render_template("visit_card.html", visit=visit, diagnoses=diagnoses,
                           services=services, prescriptions=prescriptions,
                           editable=editable, catalog=catalog)


@app.route("/visits/<int:visit_id>/update", methods=["POST"])
@roles("admin", "veterinarian")
def visit_update(visit_id):
    f = request.form
    try:
        ex("""
            UPDATE visits
               SET examination     = NULLIF(%s,''),
                   weight_kg       = NULLIF(%s,'')::numeric,
                   temperature_c   = NULLIF(%s,'')::numeric,
                   pulse_bpm       = NULLIF(%s,'')::int,
                   recommendations = NULLIF(%s,''),
                   follow_up_date  = NULLIF(%s,'')::date,
                   is_emergency    = %s
             WHERE visit_id = %s
        """, (f.get("examination", ""), f.get("weight_kg", ""), f.get("temperature_c", ""),
              f.get("pulse_bpm", ""), f.get("recommendations", ""),
              f.get("follow_up_date", ""), bool(f.get("is_emergency")), visit_id))
        flash("Медкарта сохранена", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("visit_card", visit_id=visit_id))


@app.route("/visits/<int:visit_id>/diagnosis", methods=["POST"])
@roles("admin", "veterinarian")
def visit_add_diagnosis(visit_id):
    f = request.form
    try:
        ex("""
            INSERT INTO visit_diagnoses (visit_id, diagnosis_id, is_primary, severity, notes)
            VALUES (%s, %s, %s, %s, NULLIF(%s,''))
            ON CONFLICT (visit_id, diagnosis_id)
            DO UPDATE SET is_primary = EXCLUDED.is_primary,
                          severity   = EXCLUDED.severity,
                          notes      = EXCLUDED.notes
        """, (visit_id, f["diagnosis_id"], bool(f.get("is_primary")),
              f.get("severity") or "moderate", f.get("notes", "")))
        flash("Диагноз добавлен", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("visit_card", visit_id=visit_id))


@app.route("/visits/<int:visit_id>/service", methods=["POST"])
@roles("admin", "veterinarian")
def visit_add_service(visit_id):
    f = request.form
    try:
        ex("""
            INSERT INTO visit_services (visit_id, service_id, quantity, performed_by)
            VALUES (%s, %s, %s, %s)
            ON CONFLICT (visit_id, service_id)
            DO UPDATE SET quantity = visit_services.quantity + EXCLUDED.quantity
        """, (visit_id, f["service_id"], f.get("quantity") or 1,
              session["user"].get("vet_id")))
        flash("Услуга добавлена", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("visit_card", visit_id=visit_id))


@app.route("/visits/<int:visit_id>/prescription", methods=["POST"])
@roles("admin", "veterinarian")
def visit_add_prescription(visit_id):
    f = request.form
    try:
        ex("""
            INSERT INTO prescriptions (visit_id, medication_id, quantity, dosage,
                                       frequency, duration_days, instructions)
            VALUES (%s, %s, %s, %s, %s, %s, NULLIF(%s,''))
            ON CONFLICT (visit_id, medication_id)
            DO UPDATE SET quantity = EXCLUDED.quantity, dosage = EXCLUDED.dosage,
                          frequency = EXCLUDED.frequency,
                          duration_days = EXCLUDED.duration_days
        """, (visit_id, f["medication_id"], f.get("quantity") or 1,
              f.get("dosage") or "1 доза", f.get("frequency") or "1 раз в день",
              f.get("duration_days") or 7, f.get("instructions", "")))
        flash("Назначение добавлено", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("visit_card", visit_id=visit_id))


@app.route("/visits/<int:visit_id>/vaccination", methods=["POST"])
@roles("admin", "veterinarian")
def visit_add_vaccination(visit_id):
    f = request.form
    visit = q1("SELECT pet_id, vet_id FROM visits WHERE visit_id = %s", (visit_id,))
    try:
        ex("""
            INSERT INTO vaccinations (pet_id, vaccine_id, visit_id, vet_id,
                                      administered_on, batch_number)
            VALUES (%s, %s, %s, %s, CURRENT_DATE, %s)
        """, (visit["pet_id"], f["vaccine_id"], visit_id, visit["vet_id"],
              f.get("batch_number") or "n/a"))
        flash("Вакцинация записана, дата ревакцинации рассчитана автоматически", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("visit_card", visit_id=visit_id))


@app.route("/visits/<int:visit_id>/close", methods=["POST"])
@roles("admin", "veterinarian")
def visit_close(visit_id):
    try:
        fn("SELECT sp_close_visit(%s)", (visit_id,))
        flash("Приём завершён", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("visit_card", visit_id=visit_id))


# ---------------------------------------------------------------------------
# Billing
# ---------------------------------------------------------------------------

@app.route("/invoices")
@roles("admin", "receptionist")
def invoices_list():
    status = request.args.get("status") or ""
    rows = q("""
        SELECT i.invoice_id, i.invoice_no, i.issued_at, i.due_date, i.status,
               i.total, i.paid_amount, i.total - i.paid_amount AS balance,
               o.full_name AS owner_name, o.phone
        FROM invoices i
        JOIN owners o ON o.owner_id = i.owner_id
        WHERE (%s = '' OR i.status::text = %s)
        ORDER BY i.issued_at DESC
        LIMIT 80
    """, (status, status))
    totals = q1("""
        SELECT COALESCE(SUM(total), 0)               AS billed,
               COALESCE(SUM(paid_amount), 0)         AS paid,
               COALESCE(SUM(total - paid_amount)
                 FILTER (WHERE status IN ('issued','partially_paid')), 0) AS receivable
        FROM invoices WHERE status <> 'cancelled'
    """)
    return render_template("invoices.html", invoices=rows, status=status, totals=totals)


@app.route("/visits/<int:visit_id>/invoice", methods=["POST"])
@roles("admin", "receptionist")
def invoice_generate(visit_id):
    try:
        invoice_id = fn("SELECT sp_generate_invoice(%s, %s::numeric, %s)",
                        (visit_id, request.form.get("discount_pct") or 0,
                         session["user"]["id"]))
        flash("Счёт сформирован", "ok")
        return redirect(url_for("invoice_card", invoice_id=invoice_id))
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
        return redirect(url_for("visit_card", visit_id=visit_id))


@app.route("/invoices/<int:invoice_id>")
@login_required
def invoice_card(invoice_id):
    invoice = q1("""
        SELECT i.*, o.full_name AS owner_name, o.phone, o.address,
               p.name AS pet_name, p.pet_id, v.visit_date
        FROM invoices i
        JOIN owners o      ON o.owner_id = i.owner_id
        LEFT JOIN visits v ON v.visit_id = i.visit_id
        LEFT JOIN pets p   ON p.pet_id = v.pet_id
        WHERE i.invoice_id = %s
    """, (invoice_id,))
    if not invoice:
        abort(404)
    if session["user"]["role"] == "owner" and invoice["owner_id"] != current_owner_id():
        abort(403)

    items = q("""
        SELECT kind, description, quantity, unit_price, line_total
        FROM invoice_items WHERE invoice_id = %s ORDER BY item_id
    """, (invoice_id,))
    payments = q("""
        SELECT pm.payment_id, pm.amount, pm.method, pm.paid_at, pm.reference,
               u.full_name AS received_by
        FROM payments pm
        LEFT JOIN users u ON u.user_id = pm.received_by
        WHERE pm.invoice_id = %s ORDER BY pm.paid_at
    """, (invoice_id,))
    return render_template("invoice_card.html", invoice=invoice, items=items,
                           payments=payments)


@app.route("/invoices/<int:invoice_id>/pay", methods=["POST"])
@roles("admin", "receptionist")
def invoice_pay(invoice_id):
    try:
        fn("SELECT sp_register_payment(%s, %s::numeric, %s::payment_method, %s, %s)",
           (invoice_id, request.form["amount"], request.form.get("method") or "cash",
            session["user"]["id"], request.form.get("reference") or None))
        flash("Оплата принята", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("invoice_card", invoice_id=invoice_id))


@app.route("/invoices/<int:invoice_id>/cancel", methods=["POST"])
@roles("admin")
def invoice_cancel(invoice_id):
    try:
        ex("UPDATE invoices SET status = 'cancelled' WHERE invoice_id = %s AND paid_amount = 0",
           (invoice_id,))
        flash("Счёт аннулирован", "ok")
    except Exception as exc:
        get_conn().rollback()
        flash(db.db_error_message(exc), "error")
    return redirect(url_for("invoice_card", invoice_id=invoice_id))


# ---------------------------------------------------------------------------
# Reminders, reports, administration
# ---------------------------------------------------------------------------

@app.route("/reminders")
@roles("admin", "receptionist", "veterinarian")
def reminders():
    rows = q("SELECT * FROM v_reminders ORDER BY due_date")
    overdue = [r for r in rows if r["due_date"] and r["due_date"] < date.today()]
    return render_template("reminders.html", rows=rows, overdue_count=len(overdue))


@app.route("/reports")
@roles("admin")
def reports():
    revenue = q("SELECT * FROM v_revenue_monthly ORDER BY month DESC LIMIT 14")
    kpi = q("SELECT * FROM mv_clinic_kpi ORDER BY month DESC LIMIT 14")
    services = q("SELECT * FROM v_service_stats ORDER BY revenue DESC LIMIT 15")
    vets = q("SELECT * FROM v_vet_workload ORDER BY revenue_generated DESC")
    diagnoses = q("""
        SELECT dc.name_ru, dc.category, count(*) AS cases
        FROM visit_diagnoses vd
        JOIN diagnosis_catalog dc ON dc.diagnosis_id = vd.diagnosis_id
        GROUP BY dc.name_ru, dc.category
        ORDER BY cases DESC LIMIT 12
    """)
    top_clients = q("""
        SELECT full_name, phone, pets_count, invoices_count, billed_total, paid_total
        FROM v_owner_balance ORDER BY paid_total DESC LIMIT 10
    """)
    debtors = q("""
        SELECT owner_name, owner_phone, count(*) AS invoices,
               SUM(balance_due) AS debt, MAX(days_overdue) AS max_overdue
        FROM v_outstanding_invoices
        GROUP BY owner_name, owner_phone
        HAVING SUM(balance_due) > 0
        ORDER BY debt DESC LIMIT 10
    """)
    return render_template("reports.html", revenue=revenue, kpi=kpi, services=services,
                           vets=vets, diagnoses=diagnoses, top_clients=top_clients,
                           debtors=debtors)


@app.route("/reports/refresh", methods=["POST"])
@roles("admin")
def reports_refresh():
    ex("REFRESH MATERIALIZED VIEW mv_clinic_kpi")
    flash("Материализованное представление обновлено", "ok")
    return redirect(url_for("reports"))


@app.route("/users")
@roles("admin")
def users_list():
    rows = q("""
        SELECT u.user_id, u.email, u.full_name, u.phone, u.is_active, u.last_login_at,
               r.code AS role, r.title_ru
        FROM users u JOIN roles r ON r.role_id = u.role_id
        ORDER BY r.role_id, u.full_name
    """)
    return render_template("users.html", users=rows)


@app.route("/users/new", methods=["GET", "POST"])
@roles("admin")
def user_new():
    roles_list = q("SELECT * FROM roles ORDER BY role_id")
    if request.method == "POST":
        f = request.form
        try:
            user_id = fn("""
                INSERT INTO users (role_id, email, password_hash, full_name, phone)
                VALUES (%s, %s, %s, %s, NULLIF(%s,''))
                RETURNING user_id
            """, (f["role_id"], f["email"].strip().lower(),
                  hash_password(f["password"]), f["full_name"].strip(),
                  f.get("phone", "")))
            # A veterinarian also needs a row in veterinarians
            if f.get("license_number"):
                ex("""
                    INSERT INTO veterinarians (user_id, license_number, specialization, room_number)
                    VALUES (%s, %s, %s, NULLIF(%s,''))
                """, (user_id, f["license_number"].strip(),
                      f.get("specialization") or "General practice",
                      f.get("room_number", "")))
            flash("Пользователь создан", "ok")
            return redirect(url_for("users_list"))
        except Exception as exc:
            get_conn().rollback()
            flash(db.db_error_message(exc), "error")
    return render_template("user_form.html", roles_list=roles_list)


@app.route("/users/<int:user_id>/toggle", methods=["POST"])
@roles("admin")
def user_toggle(user_id):
    if user_id == session["user"]["id"]:
        flash("Нельзя отключить собственную учётную запись", "error")
    else:
        ex("UPDATE users SET is_active = NOT is_active WHERE user_id = %s", (user_id,))
        flash("Статус учётной записи изменён", "ok")
    return redirect(url_for("users_list"))


@app.route("/audit")
@roles("admin")
def audit():
    table = request.args.get("table") or ""
    rows = q("""
        SELECT audit_id, table_name, record_id, action, changed_by, changed_at,
               old_data ->> 'status' AS status_before,
               new_data ->> 'status' AS status_after
        FROM audit_log
        WHERE (%s = '' OR table_name = %s)
        ORDER BY changed_at DESC
        LIMIT 100
    """, (table, table))
    tables = q("SELECT table_name, count(*) AS changes FROM audit_log GROUP BY 1 ORDER BY 2 DESC")
    return render_template("audit.html", rows=rows, tables=tables, table=table)


# ---------------------------------------------------------------------------
# Pet owner's private area
# ---------------------------------------------------------------------------

@app.route("/my")
@roles("owner")
def my_area():
    owner_id = current_owner_id()
    owner = q1("SELECT * FROM v_owner_balance WHERE owner_id = %s", (owner_id,))
    pets = q("SELECT * FROM v_pet_card WHERE owner_id = %s ORDER BY pet_name", (owner_id,))
    upcoming = q("""
        SELECT s.* FROM v_vet_schedule s
        JOIN pets p ON p.pet_id = s.pet_id
        WHERE p.owner_id = %s AND s.scheduled_at >= LOCALTIMESTAMP
        ORDER BY s.scheduled_at
    """, (owner_id,))
    visits = q("""
        SELECT vd.* FROM v_visit_details vd
        JOIN pets p ON p.pet_id = vd.pet_id
        WHERE p.owner_id = %s
        ORDER BY vd.visit_date DESC LIMIT 20
    """, (owner_id,))
    invoices = q("""
        SELECT invoice_id, invoice_no, issued_at, due_date, status, total, paid_amount
        FROM invoices WHERE owner_id = %s ORDER BY issued_at DESC LIMIT 20
    """, (owner_id,))
    reminders = q("""
        SELECT r.* FROM v_reminders r
        JOIN pets p ON p.pet_id = r.pet_id
        WHERE p.owner_id = %s ORDER BY r.due_date
    """, (owner_id,))
    return render_template("my_area.html", owner=owner, pets=pets, upcoming=upcoming,
                           visits=visits, invoices=invoices, reminders=reminders)


# ---------------------------------------------------------------------------

@app.route("/healthz")
def healthz():
    return {"status": "ok", "driver": db.DRIVER,
            "patients": sc("SELECT count(*) FROM pets")}


if __name__ == "__main__":
    app.run(host="127.0.0.1", port=int(os.environ.get("PORT", "5000")), debug=True)
