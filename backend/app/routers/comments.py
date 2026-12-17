"""POST/GET /posts/{postId}/comments (API doc 5.3, 5.4; SCRUM-47)."""

from fastapi import APIRouter, Depends, HTTPException, Query, Request, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.media_urls import UrlFn, absolute_url_fn
from app.models import Comment, Student
from app.pagination import DEFAULT_LIMIT, paginate
from app.schemas.posts import COMMENT_MAX, Author, CommentIn, CommentOut, CommentPage
from app.security import get_current_user
from app.services.posts import _as_utc, get_post_or_404

router = APIRouter(prefix="/posts/{post_id}/comments", tags=["comments"])


def _out(comment: Comment, url: UrlFn) -> CommentOut:
    a = comment.author
    return CommentOut(
        comment_id=comment.id,
        post_id=comment.post_id,
        student_id=a.id,
        author=Author(student_id=a.id, name=a.name, profile_photo=url(a.profile_photo)),
        text=comment.text,
        timestamp=_as_utc(comment.created_at),
    )


@router.post("", response_model=CommentOut, response_model_by_alias=True, status_code=status.HTTP_201_CREATED)
def add_comment(
    post_id: int,
    body: CommentIn,
    request: Request,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CommentOut:
    text = body.text.strip()
    if not text:
        raise HTTPException(400, "Comment can't be empty")
    if len(text) > COMMENT_MAX:
        raise HTTPException(400, f"Comment must be {COMMENT_MAX} characters or fewer")
    post = get_post_or_404(db, post_id)
    if post.comments_enabled is False:
        raise HTTPException(403, "Comments are turned off for this post")
    comment = Comment(post_id=post_id, author_id=me.id, text=text)
    db.add(comment)
    db.commit()
    db.refresh(comment)
    return _out(comment, absolute_url_fn(request))


@router.get("", response_model=CommentPage, response_model_by_alias=True)
def list_comments(
    post_id: int,
    request: Request,
    offset: int = Query(0, ge=0),
    limit: int = Query(DEFAULT_LIMIT, ge=1, description="Default 20, capped at 50"),
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> CommentPage:
    """The thread, oldest first."""
    get_post_or_404(db, post_id)
    page = paginate(
        db,
        select(Comment).where(Comment.post_id == post_id).order_by(Comment.created_at, Comment.id),
        offset,
        limit,
    )
    url = absolute_url_fn(request)
    return CommentPage(is_more=page["isMore"], items=[_out(c, url) for c in page["items"]])
