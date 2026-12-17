"""POST/DELETE /posts/{postId}/reactions (API doc 5.1, 5.2; SCRUM-46)."""

from fastapi import APIRouter, Depends, HTTPException
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import REACTION_KINDS, Reaction, Student
from app.schemas.posts import ReactionIn, ReactionOut
from app.security import get_current_user
from app.services.posts import get_post_or_404

router = APIRouter(prefix="/posts/{post_id}/reactions", tags=["reactions"])


def _state(db: Session, post_id: int, me: Student) -> ReactionOut:
    count = db.scalar(select(func.count()).select_from(Reaction).where(Reaction.post_id == post_id)) or 0
    mine = db.scalar(select(Reaction.kind).where(Reaction.post_id == post_id, Reaction.student_id == me.id))
    return ReactionOut(post_id=post_id, reaction_count=count, your_reaction=mine)


@router.post("", response_model=ReactionOut, response_model_by_alias=True)
def react(
    post_id: int,
    body: ReactionIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ReactionOut:
    """One reaction per student per post: reacting again with another emoji replaces the first."""
    if body.emoji not in REACTION_KINDS:
        raise HTTPException(400, f"emoji must be one of: {', '.join(REACTION_KINDS)}")
    get_post_or_404(db, post_id)
    existing = db.scalar(select(Reaction).where(Reaction.post_id == post_id, Reaction.student_id == me.id))
    if existing is not None:
        existing.kind = body.emoji
    else:
        db.add(Reaction(post_id=post_id, student_id=me.id, kind=body.emoji))
    try:
        db.commit()
    except IntegrityError:  # a double tap raced us to the insert; the unique key kept it to one row
        db.rollback()
        db.execute(
            Reaction.__table__.update()
            .where(Reaction.post_id == post_id, Reaction.student_id == me.id)
            .values(kind=body.emoji)
        )
        db.commit()
    return _state(db, post_id, me)


@router.delete("", response_model=ReactionOut, response_model_by_alias=True)
def unreact(
    post_id: int,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ReactionOut:
    get_post_or_404(db, post_id)
    existing = db.scalar(select(Reaction).where(Reaction.post_id == post_id, Reaction.student_id == me.id))
    if existing is None:
        raise HTTPException(404, "You have not reacted to this post")
    db.delete(existing)
    db.commit()
    return _state(db, post_id, me)
