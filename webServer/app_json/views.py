from django.contrib.auth.decorators import login_required
from django.http import JsonResponse
from django.urls import reverse
from django.utils.translation import gettext as _

from tendenci.apps.perms.decorators import is_enabled

from tendenci.apps.forums.models import Post, Topic, Forum
from tendenci.apps.forums.permissions import perms

from tendenci.apps.events.models import Event, Registrant

def _absolute_url(request, obj):
    url = obj.get_absolute_url() if hasattr(obj, "get_absolute_url") else ""
    return request.build_absolute_uri(url) if url else ""

@login_required
def posts_json(request):
    user = request.user
    qs = perms.filter_posts(user, Post.objects.all()).select_related("topic", "user")

    topic_param = (request.GET.get("topic") or "").strip()
    if topic_param:
        if topic_param.isdigit():
            qs = qs.filter(topic_id=int(topic_param))
        else:
            # Handles full URLs or paths like ".../forums/<slug>/"
            slug = topic_param.rstrip("/").split("/")[-1]
            if slug:
                qs = qs.filter(topic__slug=slug)

    posts = list(qs.order_by("-created", "-id"))

    items = [
        {
            "id": post.id,
            "guid": str(post.id),
            "created": post.created.isoformat() if post.created else None,
            "updated": post.updated.isoformat() if getattr(post, "updated", None) else None,
            "url": _absolute_url(request, post),
            "body": post.body,
            "body_text": getattr(post, "body_text", post.body),
            "author": {
                "id": post.user_id,
                "username": post.user.get_username() if post.user else "",
            },
            "topic": {
                "id": post.topic_id,
                "name": post.topic.name,
                "url": _absolute_url(request, post.topic),
            },
            "forum": {
                "id": post.topic.forum_id,
                "name": post.topic.forum.name,
                "url": _absolute_url(request, post.topic.forum),
            },
        }
        for post in posts
    ]

    return JsonResponse(
        {
            "title": str(_("Latest posts on forum")),
            "description": str(_("Latest posts on forum")),
            "link": request.build_absolute_uri(reverse("pybb:index")),
            "posts": items,
        }
    )

def topics_json(request):
    user = request.user
    qs = perms.filter_topics(user, Topic.objects.all()).select_related("forum", "user")

    forum_param = (request.GET.get("forum") or "").strip()
    if forum_param:
        if forum_param.isdigit():
            qs = qs.filter(forum_id=int(forum_param))
        else:
            # Handles full URLs or paths like ".../forums/<slug>/"
            slug = forum_param.rstrip("/").split("/")[-1]
            if slug:
                qs = qs.filter(forum__slug=slug)

    topics = list(qs.order_by("-created", "-id"))

    items = [
        {
            "id": topic.id,
            "guid": str(topic.id),
            "created": topic.created.isoformat() if topic.created else None,
            "updated": topic.updated.isoformat() if getattr(topic, "updated", None) else None,
            "url": _absolute_url(request, topic),
            "title": topic.name,
            "name": topic.name,
            "author": {
                "id": topic.user_id,
                "username": topic.user.get_username() if topic.user else "",
            },
            "forum": {
                "id": topic.forum_id,
                "name": topic.forum.name,
                "url": _absolute_url(request, topic.forum),
            },
        }
        for topic in topics
    ]

    return JsonResponse(
        {
            "title": str(_("Latest topics on forum")),
            "description": str(_("Latest topics on forum")),
            "link": request.build_absolute_uri(reverse("pybb:index")),
            "topics": items,
        }
    )

@login_required
def forums_json(request):
    user = request.user
    forums = list(
        perms.filter_forums(user, Forum.objects.all())
        .order_by("name", "id")
    )

    items = [
        {
            "id": forum.id,
            "title": forum.name,
            "category": forum.category.name,
            "url": _absolute_url(request, forum),
            "topicCount": forum.topic_count,
        }
        for forum in forums
    ]

    return JsonResponse(
        {
            "title": str(_("Forums")),
            "description": str(_("Available forum folders")),
            "link": request.build_absolute_uri(reverse("pybb:index")),
            "forums": items,
        }
    )

@is_enabled('events')
@login_required
def registrations_json(request):
    """ Logged-in user's registered events"""
    events = Event.objects.filter(registration__registrant__email=request.user.email,
                                  registration__registrant__cancel_dt=None).distinct()
    show = request.GET.get('show', 'all')
    events = events.order_by('-start_dt')

    items = [
        {
            "id": event.id,
            "title": event.title,
            "startDate": event.start_dt,
            "endDate": event.end_dt,
            "location" : event.place.name,
        }
        for event in events
    ]

    return JsonResponse(
        {
            "registrations": items,
        }
    )
