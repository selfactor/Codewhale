const redirectWorker = {
  fetch(request: Request): Response {
    const url = new URL(request.url);
    url.protocol = "https:";
    url.host = "tui.selfactor.io";
    return Response.redirect(url.toString(), 301);
  },
};

export default redirectWorker;
