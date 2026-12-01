import './ChristmasDecorations.css'

export default function ChristmasDecorations() {
  return (
    <div className="christmas-decorations" aria-hidden="true">
      <span className="christmas-garland" />
      {Array.from({ length: 11 }, (_, index) => (
        <span className="christmas-ornament" key={index} />
      ))}
    </div>
  )
}
