// Package models — constructor helpers for the model list.
package models

import "time"

// NewModel creates a /v1/models entry.
func NewModel(id, ownedBy string) Model {
	return Model{
		ID:      id,
		Object:  "model",
		Created: time.Now().Unix(),
		OwnedBy: ownedBy,
	}
}

// NewListResponse wraps a slice of Model entries.
func NewListResponse(models []Model) ListResponse {
	return ListResponse{
		Object: "list",
		Data:   models,
	}
}

// NewInfoListResponse wraps a slice of ModelInfo entries.
func NewInfoListResponse(infos []ModelInfo) InfoListResponse {
	return InfoListResponse{Data: infos}
}
