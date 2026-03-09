class PipelineSessionsController < ApplicationController
  before_action :require_authentication
  before_action :set_session, only: [:show, :start]

  def index
    @sessions = Current.user.pipeline_sessions.order(created_at: :desc)
  end

  def new
    @session = Current.user.pipeline_sessions.build
  end

  def create
    @session = Current.user.pipeline_sessions.build(session_params)

    if @session.save
      redirect_to @session, status: :see_other, notice: "Pipeline session created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
  end

  def start
    Pipeline::CoordinatorJob.perform_later(@session.id, action: "start")
    redirect_to @session, status: :see_other, notice: "Pipeline started!"
  end

  private

  def set_session
    @session = Current.user.pipeline_sessions.find(params[:id])
  end

  def session_params
    params.require(:pipeline_session).permit(:feature_request, :target_repo_path, :github_repo)
  end
end
