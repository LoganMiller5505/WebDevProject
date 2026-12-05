<%@ page contentType="text/html;charset=UTF-8" %>
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>NFL Roster Updater - Page Not Found</title>
    <link rel="stylesheet" href="styles.css">
</head>
<body>
<%@ include file="includes/header.jsp" %>

<h1>404 - Page Not Found</h1>
<p class="warn">Sorry, the page you asked for does not exist.</p>
<p><a href="<%= response.encodeURL("teams") %>">Back to the teams</a></p>

<jsp:include page="includes/footer.jsp" />
</body>
</html>
