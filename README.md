# spot. from zero to a live prototype

`public/` is the website. `supabase/` holds the database files, run in number order. There is nothing to install.
The site needs step 3 before it shows anything.

## 1. Put the code on GitHub
1. Create an account at github.com, then a new **private** repository named `sanh`.
2. On the empty repository page choose **uploading an existing file**, drag in everything in this folder, and press **Commit changes**.

## 2. Create the database (Supabase, free plan)
1. Create an account at supabase.com and a new project. Pick the Singapore region if it is offered. Save the database password somewhere safe.
2. Open **SQL Editor**. Paste all of `supabase/01_schema.sql` and press **Run**. Do this once.
3. Do the same with `02_data.sql`, `03_portals.sql`, `04_listings.sql`, `05_scouting.sql` and `06_scouted_venues.sql`, in that order.
4. Check: **Table Editor > spaces** should show 73 rows, and **venues** 228.

## 3. Connect the website to the database
1. In Supabase, open **Project Settings** and find the project URL and the **publishable** key.
2. On GitHub, open `public/config.js`, press the pencil, paste both values between the quotes, and commit.
   Never paste a **secret** or **service_role** key. This file is public.

## 4. Put it online (Vercel)
1. Create an account at vercel.com with your GitHub login. Choose **Add New > Project** and import `sanh`.
2. Leave the framework as **Other** and press **Deploy**. If it asks for an output directory, enter `public`.
3. Copy your new address. In Supabase, open **Authentication > URL Configuration** and paste it as the **Site URL**, and also under **Redirect URLs** with `/**` at the end. To sign in on preview links too, add `https://sanh-*-havy6.vercel.app/**`.

From now on, every change saved on GitHub goes live by itself.

## 5. Sign in and make yourself admin
1. On your live site press **Đăng nhập** and use **the same email as your Supabase account**.
2. Open the link in the email **in the same browser**.
3. In Supabase **SQL Editor**, run this with your email, then reload the site:

```sql
update public.profiles set role = 'admin'
where id = (select id from auth.users where email = 'you@example.com');
```

## 6. Let other people sign in
Supabase's built-in email only reaches members of your Supabase team, about 2 emails an hour, and sends a link instead of a code.
To send 6-digit codes to anyone:
1. Connect an email sender under **Authentication > Emails > SMTP Settings** (Brevo and Resend are common choices).
2. Edit both the **Magic link** and **Confirm signup** templates so they contain `{{ .Token }}`.

## Check that it works
- [ ] Send a request, reload, and it is still under **Yêu cầu của tôi**.
- [ ] Sign in on another device and see the same request.
- [ ] As admin, accept a request for a **demo** space. The customer view shows **Đã xác nhận mô phỏng**.
- [ ] As admin, a request for a **real** space can only be marked as processed or declined.
- [ ] A second, non-admin account cannot see your requests or open `#admin`.
- [ ] Claim a **demo** venue with your own account, approve it in Admin, send a request, quote it, and accept the quote.

## Good to know
- Free Supabase projects pause after a week without activity. Open the dashboard and restore it before a demo.
- To add research: `python3 build_data.py <workbook.xlsx>`, then run `04_listings.sql` again. Venues with a partner are left alone.
