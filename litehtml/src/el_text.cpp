#include "html.h"
#include "el_text.h"
#include "render_item.h"
#include "render_inline.h"
#include "document_container.h"

namespace
{
    // Nanogram fork: the word-separator characters word-spacing widens (CSS Text 3 §8.1): U+0020 and U+00A0.
    int word_separators(const std::string& text)
    {
        int n = 0;
        for(size_t i = 0; i < text.size(); i++)
        {
            if(text[i] == ' ')
                n++;
            else if(static_cast<unsigned char>(text[i]) == 0xC2 && i + 1 < text.size() &&
                    static_cast<unsigned char>(text[i + 1]) == 0xA0)
                n++;
        }
        return n;
    }
} // namespace

litehtml::el_text::el_text(const char* text, const document::ptr& doc) :
    element(doc)
{
    if(text)
    {
        m_text = text;
    }
    m_use_transformed = false;
    m_draw_spaces     = true;
    css_w().set_display(display_inline_text);
    // Telegram (VENDOR.md edit 10).
    if(doc)
    {
        doc->note_text_element(1);
        // Telegram (VENDOR.md edit 84): generated content's pieces are counted apart from the document's own text.
        if(doc->making_generated())
        {
            m_generated = true;
            doc->note_generated_piece(1);
        }
    }
}

// Telegram (VENDOR.md edit 10). A document being destroyed is no longer reachable here, and needs no count.
litehtml::el_text::~el_text()
{
    if(auto doc = get_document())
    {
        doc->note_text_element(-1);
        if(m_generated)
            doc->note_generated_piece(-1); // Telegram (VENDOR.md edit 84)
    }
}

void litehtml::el_text::get_content_size(size& sz, pixel_t /*max_width*/)
{
    measure_width();
    sz = m_size;
}

void litehtml::el_text::measure_width()
{
    if(!m_width_owed)
        return;
    m_width_owed     = false;
    m_measured_width = get_document()->container()->text_width(display_text().c_str(), m_measured_font); // edit 32.3
    m_size.width     = m_measured_width + m_spacing_width;
}

void litehtml::el_text::get_text(std::string& text) const
{
    text += m_text;
}

int litehtml::el_text::strong_direction() const
{
    if(m_strong_direction != 2)
        return m_strong_direction;
    m_strong_direction = 0;
    for(size_t i = 0; i < m_text.size();)
    {
        unsigned char c = m_text[i];
        if(c < 0x80)
        {
            if((c | 0x20) >= 'a' && (c | 0x20) <= 'z')
            {
                m_strong_direction = -1;
                break;
            }
            i++;
            continue;
        }
        size_t   n  = std::min<size_t>((c >> 5) == 6 ? 2 : (c >> 4) == 14 ? 3 : 4, m_text.size() - i);
        uint32_t cp = n == 2 ? c & 0x1F : n == 3 ? c & 0x0F : c & 0x07;
        for(size_t k = 1; k < n; k++)
            cp = (cp << 6) | (static_cast<unsigned char>(m_text[i + k]) & 0x3F);
        i += n;
        // Hebrew, Arabic, Syriac, Thaana, NKo, Samaritan and their presentation forms
        if((cp >= 0x0590 && cp <= 0x08FF) || (cp >= 0xFB1D && cp <= 0xFDFF) || (cp >= 0xFE70 && cp <= 0xFEFF) ||
           (cp >= 0x10800 && cp <= 0x10FFF) || (cp >= 0x1E800 && cp <= 0x1EFFF))
        {
            m_strong_direction = 1;
            break;
        }
        // Not punctuation, symbols, combining marks, variation selectors or emoji: a letter of a left to right script.
        if(cp >= 0xC0 && cp != 0xD7 && cp != 0xF7 && !(cp >= 0x0300 && cp <= 0x036F) && !(cp >= 0x2000 && cp <= 0x2BFF) &&
           !(cp >= 0x3000 && cp <= 0x303F) && !(cp >= 0xFE00 && cp <= 0xFE6F) && !(cp >= 0xFF00 && cp <= 0xFF20) && cp < 0x1F000)
        {
            m_strong_direction = -1;
            break;
        }
    }
    return m_strong_direction;
}

void litehtml::el_text::set_text(const std::string& text)
{
    m_text = text;
    m_strong_direction = 2;
    m_transformed_text.clear();
    m_use_transformed = false;
    m_draw_spaces     = true;
    m_size            = size();
    m_measured_font   = 0;
    m_width_owed      = false;
    m_breaker.reset();
    mark_layout_dirty();
    css_w()           = css_properties();
    css_w().set_display(display_inline_text);
}

void litehtml::el_text::compute_styles(bool /*recursive*/)
{
    mark_layout_dirty();
    element::ptr el_parent = parent();
    if(el_parent)
    {
        css_w().line_height_w() = el_parent->css().line_height();
        css_w().set_font(el_parent->css().get_font());
        css_w().set_font_metrics(el_parent->css().get_font_metrics());
        css_w().set_white_space(el_parent->css().get_white_space());
        css_w().set_overflow_wrap(el_parent->css().get_overflow_wrap());
        css_w().set_word_break(el_parent->css().get_word_break());
        css_w().set_text_transform(el_parent->css().get_text_transform());
    }
    css_w().set_display(display_inline_text);
    css_w().set_float(float_none);

    if(m_css.get_text_transform() != text_transform_none)
    {
        m_transformed_text = m_text;
        m_use_transformed  = true;
        get_document()->container()->transform_text(m_transformed_text, m_css.get_text_transform());
    } else
    {
        m_use_transformed = false;
    }

    element::ptr p = parent();
    while(p && p->css().get_display() == display_inline)
    {
        if(p->css().get_position() == element_position_relative)
        {
            css_w().set_offsets(p->css().get_offsets());
            css_w().set_position(element_position_relative);
            break;
        }
        p = p->parent();
    }
    if(p)
    {
        css_w().set_position(element_position_static);
    }

    if(is_white_space())
    {
        m_transformed_text = " ";
        m_use_transformed  = true;
    } else
    {
        if(m_text == "\t")
        {
            m_transformed_text = "    ";
            m_use_transformed  = true;
        }
        if(m_text == "\n" || m_text == "\r")
        {
            m_transformed_text = "";
            m_use_transformed  = true;
        }
    }

    font_metrics fm;
    uint_ptr     font = 0;
    if(el_parent)
    {
        font = el_parent->css().get_font();
        fm   = el_parent->css().get_font_metrics();
    }
    if(is_break() || !font)
    {
        m_size.height      = 0;
        m_size.width       = 0;
        m_measured_font    = 0;
        m_width_owed       = false;
    } else
    {
        m_size.height = fm.height;
        const int transform = m_use_transformed ? (is_white_space() ? -2 : int(m_css.get_text_transform())) : -3;
        if(m_measured_font != font || m_measured_transform != transform)
        {
            m_breaker.reset();
            m_measured_font      = font;
            m_measured_transform = transform;
            // Telegram (d533840): measured now, or by whatever reads its size first when the container measures
            // a layout's texts in one request (measures_text_later).
            m_width_owed         = true;
        }
        // Telegram (VENDOR.md edit 32.3): word-spacing widens each space, on top of the measured width.
        m_spacing_width = 0_px;
        if(is_white_space() && el_parent)
        {
            m_spacing_width = el_parent->css().get_word_spacing();
        } else if(el_parent && get_document()->container()->word_spacing_on_every_separator())
        {
            // Nanogram fork: a host that asks for it also widens preserved spaces (white-space: pre and
            // pre-wrap) and the no-break spaces inside a word, as it draws them (draw_spaced_text).
            m_spacing_width = el_parent->css().get_word_spacing() * word_separators(m_text);
        }
        if(!m_width_owed)
            m_size.width = m_measured_width + m_spacing_width;
        else if(!get_document()->container()->measures_text_later())
            measure_width();
    }
    m_draw_spaces = fm.draw_spaces;
}

std::shared_ptr<litehtml::text_breaker> litehtml::el_text::breaker()
{
    if(!m_breaker)
        m_breaker = doc_ptr()->container()->create_text_breaker(display_text(), css().get_font());
    return m_breaker;
}

bool litehtml::el_text::breaks_in_line() const
{
    return !is_space() && !is_break() && css().get_wrapping() != overflow_wrap_normal &&
           !is_one_of(css().get_white_space(), white_space_nowrap, white_space_pre);
}

bool litehtml::el_text::breaks_at_narrowest() const
{
    return css().get_wrapping() == overflow_wrap_anywhere && !is_one_of(css().get_white_space(), white_space_pre, white_space_nowrap) &&
           !is_white_space();
}

void litehtml::el_text::draw(uint_ptr hdc, pixel_t x, pixel_t y, const position* clip,
                             const std::shared_ptr<render_item>& ri)
{
    if(is_white_space() && !m_draw_spaces)
    {
        return;
    }

    const auto text_item = std::dynamic_pointer_cast<render_text>(ri);
    if(text_item && !text_item->fragments.empty())
    {
        for(const auto& fragment : text_item->fragments)
            draw(hdc, x, y, clip, fragment);
        return;
    }

    position pos  = ri->pos();
    pos.x        += x;
    pos.y        += y;
    {
        const float k = pixel_snap_scale();
        pos.y         = std::round(pos.y.value() * k) / k;
    }

    position ink = pos;
    {
        pixel_t slack = std::max(pixel_t(4), ink.height / 2_px);
        if(auto owner = parent())
        {
            float reach = 0;
            for(const auto& shadow : owner->css().get_text_shadows())
                reach = std::max(reach, std::abs(shadow.blur.val()) * 2 + std::abs(shadow.spread.val()) +
                                           std::max(std::abs(shadow.x.val()), std::abs(shadow.y.val())));
            slack += pixel_t(reach);
        }
        ink.x     -= slack;
        ink.y     -= slack;
        ink.width += slack * 2_px;
        ink.height += slack * 2_px;
    }
    if(ink.does_intersect(clip))
    {
        element::ptr el_parent = parent();
        if(el_parent)
        {
            document* doc = doc_ptr();

            uint_ptr font = el_parent->css().get_font();
            if(font)
            {
                web_color color = el_parent->css().get_color();
                // Telegram (VENDOR.md edit 40): a piece cut at its line's ellipsis draws only what fits.
                const std::string& drawn = text_item && text_item->is_fragment ? text_item->fragment_text : display_text();
                const int          bytes = ri->ellipsis_bytes();
                // Nanogram fork: a host that widens every word separator places the run's pieces itself.
                const pixel_t spacing = el_parent->css().get_word_spacing() != 0_px && !is_white_space() &&
                                                doc->container()->word_spacing_on_every_separator()
                                            ? el_parent->css().get_word_spacing()
                                            : pixel_t(0);
                const auto paint = [&](const char* text) {
                    if(spacing != 0_px)
                        doc->container()->draw_spaced_text(hdc, text, font, color, pos, spacing);
                    else
                        doc->container()->draw_text(hdc, text, font, color, pos);
                };
                if(bytes < 0)
                    paint(drawn.c_str());
                else if(bytes > 0)
                    paint(drawn.substr(0, static_cast<size_t>(bytes)).c_str());
                // The ellipsis, on this piece's baseline, in the block's font and colour.
                const auto block = bytes >= 0 ? ri->ellipsis_block() : nullptr;
                if(const uint_ptr block_font = block ? block->css().get_font() : 0)
                {
                    const char* const   glyph = "\xE2\x80\xA6";
                    const font_metrics& fm    = block->css().get_font_metrics();
                    position ellipsis(pos.x + ri->ellipsis_at(),
                                      pos.y + el_parent->css().get_font_metrics().ascent - fm.ascent,
                                      doc->container()->text_width(glyph, block_font), fm.height);
                    doc->container()->draw_text(hdc, glyph, block_font, block->css().get_color(), ellipsis);
                }
            }
        }
    }
}

std::string litehtml::el_text::dump_get_name()
{
    return "text: \"" + get_escaped_string(m_text) + "\"";
}

std::vector<std::tuple<std::string, std::string>> litehtml::el_text::dump_get_attrs()
{
    return {};
}
