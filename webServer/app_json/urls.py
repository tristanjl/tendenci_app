from django.urls import re_path
from . import views

urlpatterns = [
    #forums
    re_path(r'^forums/forums/', views.forums_json, name="json_forums"),
    re_path(r'^forums/topics/', views.topics_json, name="json_topics"),
    re_path(r'^forums/posts/', views.posts_json, name="json_posts"),

    # events registrations
    re_path(r'^registrations/', views.registrations_json, name="json_registrations"),
]