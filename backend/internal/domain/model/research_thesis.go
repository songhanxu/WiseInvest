package model

import "time"

// ResearchThesis stores a user's personal research note, core bull thesis,
// invalidation condition, baseline price/PE, and latest AI verification status
// for a stock in A-shares, US stocks, or HK stocks.
type ResearchThesis struct {
	ID            uint       `gorm:"primaryKey" json:"id"`
	UserID        uint       `gorm:"uniqueIndex:idx_research_thesis_identity;not null;index" json:"user_id"`
	Market        string     `gorm:"size:20;uniqueIndex:idx_research_thesis_identity;not null" json:"market"` // a_share, us_stock, hk_stock
	StockCode     string     `gorm:"size:30;uniqueIndex:idx_research_thesis_identity;not null" json:"stock_code"`
	Symbol        string     `gorm:"size:30;not null" json:"symbol"`
	StockName     string     `gorm:"size:100;not null" json:"stock_name"`
	BullThesis    string     `gorm:"type:text;not null" json:"bull_thesis"`
	Invalidation  string     `gorm:"type:text" json:"invalidation"`
	BaselinePrice float64    `json:"baseline_price"`
	BaselinePE    *float64   `json:"baseline_pe,omitempty"`
	CheckStatus   string     `gorm:"size:20;not null;default:'unverified'" json:"check_status"` // unverified, intact, watch, challenged
	CheckSummary  string     `gorm:"type:text" json:"check_summary,omitempty"`
	CheckedAt     *time.Time `json:"checked_at,omitempty"`
	CreatedAt     time.Time  `json:"created_at"`
	UpdatedAt     time.Time  `json:"updated_at"`
}

func (ResearchThesis) TableName() string { return "research_theses" }
