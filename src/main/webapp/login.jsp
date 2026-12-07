<%@ page contentType="text/html;charset=UTF-8"
         import="java.nio.charset.StandardCharsets, java.security.MessageDigest, javax.crypto.Mac, javax.crypto.spec.SecretKeySpec" %>
<%!
    private static final String REMEMBER_COOKIE = "rememberCommissioner";
    private static final long REMEMBER_DAYS = 30;

    private static String esc(String s) {
        if (s == null) return "";
        return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;");
    }

    private static String trim(String s) { return s == null ? "" : s.trim(); }

    /** HMAC-SHA256 of data, as hex. Used to sign the remember-me cookie so it can't be forged. */
    private static String sign(String data, String secret) {
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(new SecretKeySpec(secret.getBytes(StandardCharsets.UTF_8), "HmacSHA256"));
            StringBuilder sb = new StringBuilder();
            for (byte b : mac.doFinal(data.getBytes(StandardCharsets.UTF_8))) sb.append(String.format("%02x", b));
            return sb.toString();
        } catch (Exception ex) {
            throw new IllegalStateException(ex);
        }
    }

    /** Constant-time string comparison. */
    private static boolean same(String a, String b) {
        return MessageDigest.isEqual(a.getBytes(StandardCharsets.UTF_8), b.getBytes(StandardCharsets.UTF_8));
    }

    /** Only allow redirecting back to our own teams / capReport pages (prevents open redirects). */
    private static String safeNext(String next) {
        if (next != null && next.matches("^(teams|capReport)(\\?[A-Za-z0-9=&_%.+-]*)?$")) return next;
        return "teams";
    }

    private static Cookie rememberCookie(HttpServletRequest rq, String value, int maxAgeSeconds) {
        Cookie c = new Cookie(REMEMBER_COOKIE, value);
        String ctx = rq.getContextPath();
        c.setPath(ctx.isEmpty() ? "/" : ctx);
        c.setMaxAge(maxAgeSeconds);
        c.setHttpOnly(true);
        c.setSecure(rq.isSecure());
        c.setAttribute("SameSite", "Lax");
        return c;
    }

    private static String findCookie(HttpServletRequest rq, String name) {
        Cookie[] cookies = rq.getCookies();
        if (cookies == null) return null;
        for (Cookie c : cookies) if (c.getName().equals(name)) return c.getValue();
        return null;
    }
%>
<%
    request.setCharacterEncoding("UTF-8");

    // Credentials and the cookie-signing secret come from <context-param>s in web.xml.
    // The defaults below only exist so the demo works before you add them.
    String cfgUser = application.getInitParameter("commissionerUser");
    String cfgPass = application.getInitParameter("commissionerPassword");
    String secret  = application.getInitParameter("rememberSecret");
    if (cfgUser == null || cfgUser.isEmpty()) cfgUser = "commish";
    if (cfgPass == null || cfgPass.isEmpty()) cfgPass = "27-10";
    if (secret == null || secret.isEmpty())   secret = "change-this-secret";

    String ctx = request.getContextPath();
    String next = safeNext(request.getParameter("next"));
    String error = null;
    String username = "";

    // ----- Log out: end the session and delete the remember-me cookie -----
    if ("logout".equals(request.getParameter("action"))) {
        session.invalidate();
        response.addCookie(rememberCookie(request, "", 0));
        response.sendRedirect(response.encodeRedirectURL(ctx + "/login?msg=loggedout"));
        return;
    }

    boolean loggedIn = session.getAttribute("commissioner") != null;

    // ----- Remember me: a valid signed cookie logs the commissioner in without the form -----
    if (!loggedIn && "GET".equalsIgnoreCase(request.getMethod())) {
        String token = findCookie(request, REMEMBER_COOKIE);
        if (token != null) {
            boolean valid = false;
            String[] parts = token.split(":");
            if (parts.length == 3) {
                try {
                    long expiry = Long.parseLong(parts[1]);
                    valid = parts[0].equals(cfgUser)
                            && expiry > System.currentTimeMillis()
                            && same(sign(parts[0] + ":" + parts[1], secret), parts[2]);
                } catch (NumberFormatException ignore) { }
            }
            if (valid) {
                session.invalidate();                       // new session id on login
                request.getSession(true).setAttribute("commissioner", cfgUser);
                response.sendRedirect(response.encodeRedirectURL(ctx + "/" + next));
                return;
            }
            response.addCookie(rememberCookie(request, "", 0));   // clear a bad or expired cookie
        }
    }

    // ----- Form submit -----
    if (!loggedIn && "POST".equalsIgnoreCase(request.getMethod())) {
        username = trim(request.getParameter("username"));
        String password = request.getParameter("password") == null ? "" : request.getParameter("password");

        if (same(username, cfgUser) && same(password, cfgPass)) {
            session.invalidate();                           // new session id on login
            request.getSession(true).setAttribute("commissioner", cfgUser);

            if (request.getParameter("remember") != null) {
                long expiry = System.currentTimeMillis() + REMEMBER_DAYS * 24L * 3600L * 1000L;
                String data = cfgUser + ":" + expiry;
                response.addCookie(rememberCookie(request, data + ":" + sign(data, secret),
                        (int) (REMEMBER_DAYS * 24 * 3600)));
            } else {
                response.addCookie(rememberCookie(request, "", 0));
            }
            response.sendRedirect(response.encodeRedirectURL(ctx + "/" + next));
            return;
        }
        error = "Invalid username or password.";
    }

    String notice = null;
    if ("loggedout".equals(request.getParameter("msg"))) notice = "You have been logged out.";
    else if (request.getParameter("next") != null && !loggedIn) notice = "Please log in as the commissioner to continue.";
%>
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>NFL Roster Updater - Commissioner Login</title>
    <link rel="stylesheet" href="styles.css">
    <style>
        .login-box label { display: block; margin: 8px 0; }
        .login-box input[type=text], .login-box input[type=password] { width: 16em; }
        .login-box label.inline { display: inline; }
        .error   { font-weight: bold; }
        .success { font-weight: bold; }
    </style>
</head>
<body>
<%@ include file="includes/header.jsp" %>

<h1>Commissioner Login</h1>

<% if (notice != null) { %><p class="success"><%= esc(notice) %></p><% } %>
<% if (error != null) { %><p class="error"><%= esc(error) %></p><% } %>

<% if (loggedIn) { %>

    <p>You are logged in as <strong><%= esc(String.valueOf(session.getAttribute("commissioner"))) %></strong>.</p>
    <p>
        <a href="<%= response.encodeURL("teams") %>">Teams</a> |
        <a href="<%= response.encodeURL("capReport") %>">Cap report</a> |
        <a href="<%= response.encodeURL("login?action=logout") %>">Log out</a>
    </p>

<% } else { %>

    <form method="post" action="<%= response.encodeURL("login") %>" class="login-box">
        <input type="hidden" name="next" value="<%= esc(next) %>">
        <label>Username
            <input type="text" name="username" value="<%= esc(username) %>" required autofocus>
        </label>
        <label>Password
            <input type="password" name="password" required>
        </label>
        <label class="inline">
            <input type="checkbox" name="remember"> Remember me for <%= REMEMBER_DAYS %> days
        </label>
        <p><button type="submit">Log in</button></p>
    </form>

<% } %>

<jsp:include page="includes/footer.jsp" />
</body>
</html>
