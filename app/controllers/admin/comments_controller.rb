module Admin
  class CommentsController < Admin::BaseController
    before_action :set_comment, only: %i[unspam spam]

    def index
      @admin_title = 'Comments'
      @pagy, @comments = pagy(filtered_comments.includes(:commenter, possibly_deleted_asset: :possibly_deleted_user))
    end

    def unspam
      CommentCommand.new(@comment).unspam_and_restore
      respond_with_comment_row
    end

    def spam
      CommentCommand.new(@comment).spam_and_soft_delete
      respond_with_comment_row
    end

    private

    def respond_with_comment_row
      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace(@comment, partial: 'admin/comments/comment', locals: { comment: @comment })
        end
        format.html { redirect_back(fallback_location: root_path, status: :see_other) }
      end
    end

    def filtered_comments
      return Comment.search(permitted_params[:q]) if permitted_params[:q].present?

      Comment.filter_by(permitted_params[:filter_by])
    end

    def permitted_params
      params.permit(:filter_by, :q)
    end

    def set_comment
      @comment = Comment.with_deleted.find(params[:id])
    end
  end
end
