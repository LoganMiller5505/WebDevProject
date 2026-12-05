<%@ page contentType="text/html;charset=UTF-8" isErrorPage="true" %>
<!DOCTYPE html>
<html>
<head>
    <meta charset="UTF-8">
    <title>NFL Roster Updater - Error</title>
    <link rel="stylesheet" href="styles.css">
</head>
<body>
<%@ include file="includes/header.jsp" %>

<h1>Something went wrong</h1>
<p class="warn">The app ran into a problem with your request.</p>
<p>Type: <%= exception.getClass().getName() %></p>
<p>Message: <%= exception.getMessage() %></p>
<p><a href="<%= response.encodeURL("teams") %>">Back to the teams</a></p>

<jsp:include page="includes/footer.jsp" />
</body>
</html>
